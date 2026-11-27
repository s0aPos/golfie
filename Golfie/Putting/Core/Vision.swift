import Foundation
import CoreVideo
import CoreGraphics

/// A locked BGRA pixel buffer view.
struct PixelView {
    let base: UnsafePointer<UInt8>
    let width: Int
    let height: Int
    let bytesPerRow: Int

    @inline(__always) func rgb(_ x: Int, _ y: Int) -> (Float, Float, Float) {
        let p = base + y * bytesPerRow + x * 4
        return (Float(p[2]) / 255, Float(p[1]) / 255, Float(p[0]) / 255)
    }
}

func withPixels<T>(_ buffer: CVPixelBuffer, _ body: (PixelView) -> T) -> T {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let view = PixelView(
        base: CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self),
        width: CVPixelBufferGetWidth(buffer),
        height: CVPixelBufferGetHeight(buffer),
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer))
    return body(view)
}

@inline(__always)
func hsv(_ r: Float, _ g: Float, _ b: Float) -> (h: Float, s: Float, v: Float) {
    let mx = max(r, g, b), mn = min(r, g, b)
    let d = mx - mn
    var h: Float = 0
    if d > 1e-6 {
        if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { h = 60 * ((b - r) / d + 2) }
        else { h = 60 * ((r - g) / d + 4) }
        if h < 0 { h += 360 }
    }
    return (h, mx > 1e-6 ? d / mx : 0, mx)
}

/// Samples the median colour around a pixel (for tap-to-pick colour).
func sampleColor(_ buffer: CVPixelBuffer, at p: Vec2, radius: Int = 2) -> ColorTarget? {
    withPixels(buffer) { v in
        let cx = Int(p.x.rounded()), cy = Int(p.y.rounded())
        var hs: [Float] = [], ss: [Float] = [], vs: [Float] = []
        var sinSum: Float = 0, cosSum: Float = 0
        for y in max(0, cy - radius)...min(v.height - 1, cy + radius) {
            for x in max(0, cx - radius)...min(v.width - 1, cx + radius) {
                let (r, g, b) = v.rgb(x, y)
                let c = hsv(r, g, b)
                hs.append(c.h); ss.append(c.s); vs.append(c.v)
                sinSum += sin(c.h * .pi / 180) * c.s; cosSum += cos(c.h * .pi / 180) * c.s
            }
        }
        guard !hs.isEmpty else { return nil }
        var h = Double(atan2(sinSum, cosSum)) * deg
        if h < 0 { h += 360 }
        let s = median(ss.map(Double.init)), val = median(vs.map(Double.init))
        return ColorTarget(h: h, s: s, v: val)
    }
}

struct Blob {
    var centroid: Vec2
    var area: Int
    var bboxW: Int
    var bboxH: Int
    /// Filled fraction of the bounding ellipse; ~1 for a disc.
    var roundness: Double {
        let ellipse = Double.pi / 4 * Double(bboxW * bboxH)
        return ellipse > 0 ? Double(area) / ellipse : 0
    }
}

struct BlobQuery {
    var target: ColorTarget
    var minArea: Int
    var maxArea: Int
    var requireRound: Bool = false
    var roi: CGRect? = nil              // pixel region to search (nil = whole frame)
    var near: Vec2? = nil               // prefer blobs close to this point
    var polygon: [Vec2]? = nil          // reject blobs whose centroid lies outside this polygon
}

enum BlobFinder {
    /// Connected-component search for blobs matching a colour. Returns the best candidate.
    static func find(in v: PixelView, _ q: BlobQuery) -> Blob? {
        let full = CGRect(x: 0, y: 0, width: v.width, height: v.height)
        let r = (q.roi ?? full).intersection(full).integral
        guard r.width >= 2, r.height >= 2 else { return nil }
        let x0 = Int(r.minX), y0 = Int(r.minY), w = Int(r.width), h = Int(r.height)
        var mask = [UInt8](repeating: 0, count: w * h)
        mask.withUnsafeMutableBufferPointer { m in
            for y in 0..<h {
                let row = v.base + (y0 + y) * v.bytesPerRow + x0 * 4
                for x in 0..<w {
                    let p = row + x * 4
                    let c = hsv(Float(p[2]) / 255, Float(p[1]) / 255, Float(p[0]) / 255)
                    if q.target.matches(h: c.h, s: c.s, v: c.v) { m[y * w + x] = 1 }
                }
            }
        }
        var best: Blob?
        var bestScore = -Double.infinity
        var stack: [Int] = []
        for sy in 0..<h {
            for sx in 0..<w where mask[sy * w + sx] == 1 {
                // Flood fill.
                stack.removeAll(keepingCapacity: true)
                stack.append(sy * w + sx)
                mask[sy * w + sx] = 2
                var area = 0, sumX = 0.0, sumY = 0.0
                var minX = sx, maxX = sx, minY = sy, maxY = sy
                while let idx = stack.popLast() {
                    let px = idx % w, py = idx / w
                    area += 1; sumX += Double(px); sumY += Double(py)
                    if px < minX { minX = px }; if px > maxX { maxX = px }
                    if py < minY { minY = py }; if py > maxY { maxY = py }
                    if px > 0, mask[idx - 1] == 1 { mask[idx - 1] = 2; stack.append(idx - 1) }
                    if px < w - 1, mask[idx + 1] == 1 { mask[idx + 1] = 2; stack.append(idx + 1) }
                    if py > 0, mask[idx - w] == 1 { mask[idx - w] = 2; stack.append(idx - w) }
                    if py < h - 1, mask[idx + w] == 1 { mask[idx + w] = 2; stack.append(idx + w) }
                }
                guard area >= q.minArea, area <= q.maxArea else { continue }
                let blob = Blob(centroid: Vec2(sumX / Double(area) + Double(x0) + 0.5, sumY / Double(area) + Double(y0) + 0.5),
                                area: area, bboxW: maxX - minX + 1, bboxH: maxY - minY + 1)
                if q.requireRound {
                    let ar = Double(blob.bboxW) / Double(blob.bboxH)
                    guard blob.roundness > 0.6, ar > 0.55, ar < 1.8 else { continue }
                }
                if let poly = q.polygon, !pointInPolygon(blob.centroid, poly) { continue }
                var score = Double(area).squareRoot()
                if let near = q.near { score = -blob.centroid.distance(to: near) + 0.01 * score }
                if score > bestScore { bestScore = score; best = blob }
            }
        }
        return best
    }
}

func pointInPolygon(_ p: Vec2, _ poly: [Vec2]) -> Bool {
    var inside = false
    var j = poly.count - 1
    for i in 0..<poly.count {
        let a = poly[i], b = poly[j]
        if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
        j = i
    }
    return inside
}

func expandPolygon(_ poly: [Vec2], by factor: Double) -> [Vec2] {
    let c = poly.reduce(Vec2.zero, +) / Double(poly.count)
    return poly.map { c + ($0 - c) * factor }
}

// MARK: - Mat detection

enum MatDetector {
    /// Finds the dark mat as the largest dark region and returns its four corners (TL, TR, BR, BL) in full-resolution pixels.
    static func detect(in v: PixelView, expectedAspect: Double?) -> [Vec2]? {
        // Downsample to ~320 px wide luma image.
        let step = max(1, v.width / 320)
        let w = v.width / step, h = v.height / step
        var luma = [UInt8](repeating: 0, count: w * h)
        var hist = [Int](repeating: 0, count: 256)
        for y in 0..<h {
            for x in 0..<w {
                let p = v.base + (y * step) * v.bytesPerRow + (x * step) * 4
                let l = (Int(p[2]) * 77 + Int(p[1]) * 150 + Int(p[0]) * 29) >> 8
                luma[y * w + x] = UInt8(l)
                hist[l] += 1
            }
        }
        let threshold = otsu(hist, total: w * h)
        // Mask of dark pixels.
        var mask = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) where Int(luma[i]) < threshold { mask[i] = 1 }
        // Largest connected component.
        var bestPixels: [Int] = []
        var stack: [Int] = []
        for s in 0..<(w * h) where mask[s] == 1 {
            var pixels: [Int] = []
            stack.append(s); mask[s] = 2
            while let idx = stack.popLast() {
                pixels.append(idx)
                let px = idx % w, py = idx / w
                if px > 0, mask[idx - 1] == 1 { mask[idx - 1] = 2; stack.append(idx - 1) }
                if px < w - 1, mask[idx + 1] == 1 { mask[idx + 1] = 2; stack.append(idx + 1) }
                if py > 0, mask[idx - w] == 1 { mask[idx - w] = 2; stack.append(idx - w) }
                if py < h - 1, mask[idx + w] == 1 { mask[idx + w] = 2; stack.append(idx + w) }
            }
            if pixels.count > bestPixels.count { bestPixels = pixels }
        }
        guard bestPixels.count > (w * h) / 40 else { return nil }
        // Corner points via extremes along the diagonals (robust to the white lines/holes punched out of the mat).
        var tl = Vec2(0, 0), tr = Vec2(0, 0), br = Vec2(0, 0), bl = Vec2(0, 0)
        var minS = Double.infinity, maxS = -Double.infinity, minD = Double.infinity, maxD = -Double.infinity
        for idx in bestPixels {
            let x = Double(idx % w), y = Double(idx / w)
            let s = x + y, d = x - y
            if s < minS { minS = s; tl = Vec2(x, y) }
            if s > maxS { maxS = s; br = Vec2(x, y) }
            if d > maxD { maxD = d; tr = Vec2(x, y) }
            if d < minD { minD = d; bl = Vec2(x, y) }
        }
        // Pull corners outward by half a pixel to the cell corner, then scale up.
        let k = Double(step)
        let corners = [tl, tr, br, bl].map { Vec2(($0.x + 0.5) * k, ($0.y + 0.5) * k) }
        // Sanity: aspect ratio.
        let top = corners[0].distance(to: corners[1]), left = corners[0].distance(to: corners[3])
        guard top > 10, left > 10 else { return nil }
        if let expected = expectedAspect {
            let aspect = top / left
            // Perspective squeezes things, so be generous.
            if aspect < expected * 0.6 || aspect > expected * 1.6 { return nil }
        }
        return corners
    }

    private static func otsu(_ hist: [Int], total: Int) -> Int {
        var sum = 0.0
        for i in 0..<256 { sum += Double(i * hist[i]) }
        var sumB = 0.0, wB = 0, best = 0.0, threshold = 60
        for t in 0..<256 {
            wB += hist[t]
            if wB == 0 { continue }
            let wF = total - wB
            if wF == 0 { break }
            sumB += Double(t * hist[t])
            let mB = sumB / Double(wB), mF = (sum - sumB) / Double(wF)
            let between = Double(wB) * Double(wF) * (mB - mF) * (mB - mF)
            if between > best { best = between; threshold = t }
        }
        return min(max(threshold, 20), 140)
    }
}

// MARK: - Image helpers

func makeCGImage(from buffer: CVPixelBuffer) -> CGImage? {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
    let cs = CGColorSpaceCreateDeviceRGB()
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    guard let ctx = CGContext(data: base, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                              bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: cs, bitmapInfo: info)
    else { return nil }
    return ctx.makeImage()
}
