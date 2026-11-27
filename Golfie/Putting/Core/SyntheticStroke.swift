import Foundation
import AVFoundation
import CoreGraphics
import CoreVideo

/// Renders a fake overhead putting video with a known stroke, so the whole pipeline can be tested and demoed without a camera.
struct SyntheticStroke {
    struct Truth {
        var faceImpact: Double
        var pathImpact: Double
        var headSpeedImpact: Double   // m/s
        var ballSpeed: Double         // m/s
        var startLineAway: Double
        var backLength: Double
        var followLength: Double
        var impactTime: Double
        var topTime: Double
        var corners: [Vec2]
    }

    var faceImpact = 1.5          // degrees, + = open
    var pathImpact = 2.0          // degrees, + = in-to-out
    var backLength = 120.0        // mm
    var followLength = 140.0
    var backTime = 0.50
    var forwardTime = 0.28        // top -> end of follow-through
    var fps = 240.0
    var width = 960
    var height = 540
    var impactOffset = 4.0        // mm toward toe
    var settings = SyntheticStroke.demoSettings()

    static func demoSettings() -> AppSettings {
        var s = AppSettings()
        s.matLengthMM = 920; s.matWidthMM = 250
        s.handedness = .right; s.targetDirection = .right
        s.colors[.heel] = ColorTarget(h: 0, s: 0.9, v: 1)        // red
        s.colors[.toe] = ColorTarget(h: 120, s: 0.9, v: 0.9)     // green
        s.colors[.back] = ColorTarget(h: 220, s: 0.9, v: 1)      // blue
        s.colors[.ball] = ColorTarget(h: 30, s: 0.9, v: 1)       // orange
        return s
    }

    func makeVideo(at url: URL) async throws -> Truth {
        try? FileManager.default.removeItem(at: url)
        let L = settings.matLengthMM, W = settings.matWidthMM
        let matPts = [Vec2(-L / 2, W / 2), Vec2(L / 2, W / 2), Vec2(L / 2, -W / 2), Vec2(-L / 2, -W / 2)]
        let sx = Double(width) / 960, sy = Double(height) / 540
        // Slightly keystoned camera view of the mat.
        let corners = [Vec2(70 * sx, 150 * sy), Vec2(890 * sx, 138 * sy), Vec2(902 * sx, 405 * sy), Vec2(58 * sx, 392 * sy)]
        let matToImg = Homography.fit(src: matPts, dst: corners)!
        let targetRight = settings.targetDirection == .right
        let playerAtTop = settings.playerAtTop
        func img(_ u: Double, _ w: Double) -> CGPoint {
            let x = targetRight ? u : -u
            let y = playerAtTop ? -w : w
            return matToImg.apply(Vec2(x, y)).cg
        }

        // ---- Kinematics ----
        let ballR = settings.ballDiameterMM / 2
        let uAddress = -ballR
        let uTop = uAddress - backLength
        let uFinish = uAddress + followLength
        let t0 = 0.35
        let tTop = t0 + backTime
        let tEnd = tTop + forwardTime
        let totalT = tEnd + 0.55
        let tanP = tan(pathImpact * rad)
        let kappa = 0.0006
        let uImp = uAddress

        func headU(_ t: Double) -> Double {
            if t <= t0 { return uAddress }
            if t <= tTop { let s = (t - t0) / backTime; return uAddress - backLength * (1 - cos(.pi * s)) / 2 }
            if t <= tEnd { let s = (t - tTop) / forwardTime; return uTop + (uFinish - uTop) * (1 - cos(.pi * s)) / 2 }
            return uFinish
        }
        // Impact: when head passes uAddress going forward.
        var tImp = tTop
        do {
            var lo = tTop, hi = tEnd
            for _ in 0..<60 { let mid = (lo + hi) / 2; if headU(mid) < uImp { lo = mid } else { hi = mid } }
            tImp = (lo + hi) / 2
        }
        func headW(_ t: Double) -> Double {
            let u = headU(t) - uImp
            return tanP * u - kappa * u * u
        }
        func face(_ t: Double) -> Double { faceImpact - 0.02 * (headU(t) - uImp) }   // degrees
        let eps = 1e-4
        let speedImp = ((headU(tImp + eps) - headU(tImp - eps)) / (2 * eps)) / 1000   // m/s (w contribution negligible)
        let headSpeedVec = Vec2((headU(tImp + eps) - headU(tImp - eps)) / (2 * eps), (headW(tImp + eps) - headW(tImp - eps)) / (2 * eps))
        let headSpeed = headSpeedVec.length / 1000
        _ = speedImp
        let ballSpeed = headSpeed * 1.5
        let startLine = 0.85 * faceImpact + 0.15 * pathImpact
        let ballVel = Vec2(cos(startLine * rad), sin(startLine * rad)) * (ballSpeed * 1000)
        // Ball rests at origin offset so that the face centre meets it with the requested toe offset.
        let ballRest = Vec2(0, headW(tImp) + impactOffset * cos(faceImpact * rad)) + Vec2(0, 0)

        // ---- Writer ----
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoMaxKeyFrameIntervalKey: 30]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let frameCount = Int(totalT * fps)
        let scale = Double(width) / 960
        for f in 0..<frameCount {
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            let t = Double(f) / fps
            guard let pool = adaptor.pixelBufferPool else { break }
            var pbOpt: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pbOpt)
            guard let pb = pbOpt else { break }
            CVPixelBufferLockBaseAddress(pb, [])
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            ctx.translateBy(x: 0, y: CGFloat(height)); ctx.scaleBy(x: 1, y: -1)
            // Floor
            ctx.setFillColor(CGColor(red: 0.62, green: 0.74, blue: 0.5, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Mat
            ctx.setFillColor(CGColor(red: 0.04, green: 0.04, blue: 0.04, alpha: 1))
            ctx.beginPath()
            ctx.move(to: corners[0].cg)
            for c in corners.dropFirst() { ctx.addLine(to: c.cg) }
            ctx.closePath(); ctx.fillPath()
            // White gate lines and rails (a white ball would merge with these; use a coloured ball).
            ctx.setStrokeColor(CGColor(gray: 0.95, alpha: 1)); ctx.setLineWidth(2 * scale)
            for x in stride(from: -400.0, through: 400.0, by: 25.0) {
                ctx.move(to: matToImg.apply(Vec2(x, -90)).cg); ctx.addLine(to: matToImg.apply(Vec2(x, 90)).cg)
            }
            ctx.move(to: matToImg.apply(Vec2(-430, -115)).cg); ctx.addLine(to: matToImg.apply(Vec2(430, -115)).cg)
            ctx.strokePath()

            // Head markers
            let uc = headU(t), wc = headW(t)
            let phi = face(t) * rad
            let n = Vec2(cos(phi), sin(phi)), fv = Vec2(-sin(phi), cos(phi))
            let c = Vec2(uc, wc)
            func dot(_ p: Vec2, _ color: ColorTarget, r: Double) {
                let cg = img(p.x, p.y)
                let (rr, gg, bb) = rgb(from: color)
                ctx.setFillColor(CGColor(red: rr, green: gg, blue: bb, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: cg.x - r, y: cg.y - r, width: 2 * r, height: 2 * r))
            }
            dot(c - fv * 45, settings.colors[.heel]!, r: 5 * scale)
            dot(c + fv * 45, settings.colors[.toe]!, r: 5 * scale)
            dot(c - n * 60, settings.colors[.back]!, r: 5 * scale)
            // Ball
            let bp = t < tImp ? ballRest : ballRest + ballVel * (t - tImp)
            dot(bp, settings.colors[.ball]!, r: 8 * scale)
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? TrackingError.cannotRead }
        return Truth(faceImpact: faceImpact, pathImpact: pathImpact, headSpeedImpact: headSpeed, ballSpeed: ballSpeed,
                     startLineAway: startLine, backLength: backLength, followLength: followLength + 0, impactTime: tImp,
                     topTime: tTop, corners: corners)
    }

    private func rgb(from c: ColorTarget) -> (CGFloat, CGFloat, CGFloat) {
        let h = c.h / 60, s = c.s, v = c.v
        let i = Int(h) % 6, f = h - floor(h)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let r: (Double, Double, Double)
        switch i {
        case 0: r = (v, t, p); case 1: r = (q, v, p); case 2: r = (p, v, t)
        case 3: r = (p, q, v); case 4: r = (t, p, v); default: r = (v, p, q)
        }
        return (CGFloat(r.0), CGFloat(r.1), CGFloat(r.2))
    }
}
