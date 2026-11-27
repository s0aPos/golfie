import Foundation

enum AnalysisError: LocalizedError {
    case noAddress, notEnoughData, badCalibration
    var errorDescription: String? {
        switch self {
        case .noAddress: return "Couldn't see at least two putter stickers at address. Check the sticker colours in Setup."
        case .notEnoughData: return "Couldn't track the putter through the stroke."
        case .badCalibration: return "The mat calibration is invalid."
        }
    }
}

/// Turns raw pixel tracks into putting metrics.
struct StrokeAnalyzer {
    var settings: AppSettings

    private struct Pose { var c: Vec2; var delta: Double }

    func analyze(_ tracking: TrackingResult) throws -> StrokeMetrics {
        try analyze(samples: tracking.samples, corners: tracking.corners, fps: tracking.fps,
                    calibrationSource: tracking.calibrationSource)
    }

    func analyze(samples: [FrameSample], corners: [Vec2], fps: Double, calibrationSource: String = "") throws -> StrokeMetrics {
        guard corners.count == 4 else { throw AnalysisError.badCalibration }
        let L = settings.matLengthMM, W = settings.matWidthMM
        let matPts = [Vec2(-L / 2, W / 2), Vec2(L / 2, W / 2), Vec2(L / 2, -W / 2), Vec2(-L / 2, -W / 2)]
        guard let H = Homography.fit(src: corners, dst: matPts) else { throw AnalysisError.badCalibration }
        let targetRight = settings.targetDirection == .right
        let playerAtTop = settings.playerAtTop
        func uw(_ p: Vec2) -> Vec2 {
            let m = H.apply(p)
            return Vec2(targetRight ? m.x : -m.x, playerAtTop ? -m.y : m.y)
        }

        let n = samples.count
        guard n > 12 else { throw AnalysisError.notEnoughData }
        let times = samples.map(\.t)
        let dt = (times[n - 1] - times[0]) / Double(n - 1)   // mean interval; robust to timestamp rounding
        guard dt > 0 else { throw AnalysisError.notEnoughData }

        var m = StrokeMetrics()
        m.fps = fps
        m.rightSign = settings.handedness == .right ? 1 : -1
        m.calibrationSource = calibrationSource
        m.matLength = L; m.matWidth = W

        // ---- Marker positions in (u, w) ----
        let heel = samples.map { $0.heel.map(uw) }
        let toe = samples.map { $0.toe.map(uw) }
        let back = samples.map { $0.back.map(uw) }
        let ball = samples.map { $0.ball.map(uw) }

        // ---- Rigid head model from the address frames ----
        func avgAddress(_ a: [Vec2?]) -> Vec2? {
            let v = a.prefix(12).compactMap { $0 }
            guard v.count >= 3 else { return nil }
            return Vec2(median(v.map(\.x)), median(v.map(\.y)))
        }
        guard let heelA = avgAddress(heel), let toeA = avgAddress(toe) else { throw AnalysisError.noAddress }
        let backA = avgAddress(back)
        let centre0 = (heelA + toeA) / 2
        let model: [Vec2?] = [heelA - centre0, toeA - centre0, backA.map { $0 - centre0 }]
        let v0 = toeA - heelA
        var n0 = Vec2(-v0.y, v0.x).unit
        if n0.x < 0 { n0 = n0 * -1 }
        let face0 = atan2(n0.y, n0.x)

        // ---- Per-frame pose ----
        var poses = [Pose?](repeating: nil, count: n)
        var prevDelta = 0.0
        var good = 0
        for i in 0..<n {
            let pts = [heel[i], toe[i], back[i]]
            var pairs: [(Vec2, Vec2)] = []
            for k in 0..<3 { if let mp = model[k], let p = pts[k] { pairs.append((mp, p)) } }
            guard pairs.count >= 2 else { continue }
            good += 1
            let mc = pairs.reduce(Vec2.zero) { $0 + $1.0 } / Double(pairs.count)
            let pc = pairs.reduce(Vec2.zero) { $0 + $1.1 } / Double(pairs.count)
            var sd = 0.0, sc = 0.0
            for (a, b) in pairs { let ma = a - mc, pb = b - pc; sd += ma.dot(pb); sc += ma.cross(pb) }
            var delta = atan2(sc, sd)
            delta = prevDelta + wrapAngle(delta - prevDelta)
            prevDelta = delta
            let tr = pairs.reduce(Vec2.zero) { $0 + ($1.1 - $1.0.rotated(delta)) } / Double(pairs.count)
            poses[i] = Pose(c: tr, delta: delta)
        }
        m.trackingQuality = Double(good) / Double(n)
        guard let first = poses.firstIndex(where: { $0 != nil }), let last = poses.lastIndex(where: { $0 != nil }), last - first > 10
        else { throw AnalysisError.notEnoughData }

        // Fill gaps by linear interpolation.
        var cu = [Double](repeating: 0, count: n), cw = cu, cd = cu
        var i = first
        while i <= last {
            if let p = poses[i] { cu[i] = p.c.x; cw[i] = p.c.y; cd[i] = p.delta; i += 1; continue }
            var j = i
            while j <= last, poses[j] == nil { j += 1 }
            let a = poses[i - 1]!, b = poses[j]!
            for k in i..<j {
                let f = Double(k - (i - 1)) / Double(j - (i - 1))
                cu[k] = a.c.x + (b.c.x - a.c.x) * f
                cw[k] = a.c.y + (b.c.y - a.c.y) * f
                cd[k] = a.delta + (b.delta - a.delta) * f
            }
            i = j
        }
        // Smooth and differentiate.
        let su = smooth(cu), sw = smooth(cw), sd = smooth(cd)
        let vu = derivative(su, dt), vw = derivative(sw, dt), vd = derivative(sd, dt)
        let speed = (0..<n).map { (vu[$0] * vu[$0] + vw[$0] * vw[$0]).squareRoot() / 1000.0 }   // m/s
        func faceDeg(_ i: Int) -> Double { (face0 + sd[i]) * deg }

        // ---- Ball rest position and impact moment ----
        let restSamples = ball.prefix(15).compactMap { $0 }
        var b0: Vec2?
        if restSamples.count >= 3 { b0 = Vec2(median(restSamples.map(\.x)), median(restSamples.map(\.y))) }
        var impactT: Double?
        var ballVel: Vec2?
        if let b0 {
            var moveIdx: Int?
            var streak = 0
            for k in first...last {
                if let b = ball[k], b.distance(to: b0) > 3.0 {
                    streak += 1
                    if streak >= 2 { moveIdx = k - 1; break }
                } else if ball[k] != nil { streak = 0 }
            }
            if let mi = moveIdx {
                // Fit ball motion over the first ~80 ms after it starts moving.
                var ts: [Double] = [], xs: [Double] = [], ys: [Double] = []
                for k in mi..<n {
                    guard let b = ball[k] else { continue }
                    if times[k] - times[mi] > 0.08 || b.distance(to: b0) > 500 { break }
                    ts.append(times[k]); xs.append(b.x); ys.append(b.y)
                }
                if ts.count >= 3, let vx = slope(ts, xs), let vy = slope(ts, ys) {
                    ballVel = Vec2(vx.0, vy.0)
                    let x0 = Vec2(vx.1, vy.1)   // position at t = 0 (intercept form: x(t) = x0 + v t)
                    let v = ballVel!
                    if v.dot(v) > 1 {
                        let tStar = (b0 - x0).dot(v) / v.dot(v)
                        impactT = min(max(tStar, times[max(first, mi - 2)]), times[mi + 1])
                    }
                }
                if impactT == nil { impactT = times[mi] }
            }
        }
        m.ballDetected = impactT != nil && ballVel != nil
        // Fallback impact: peak head speed.
        let peakAll = (first...last).max(by: { speed[$0] < speed[$1] }) ?? first
        let tImp = impactT ?? times[peakAll]
        let impIdx = (first...last).min(by: { abs(times[$0] - tImp) < abs(times[$1] - tImp) }) ?? peakAll
        m.impactTime = tImp

        func interp(_ arr: [Double], _ t: Double) -> Double {
            let f = (t - times[0]) / dt
            let lo = min(max(Int(f.rounded(.down)), 0), n - 2)
            let a = min(max(f - Double(lo), 0), 1)
            return arr[lo] * (1 - a) + arr[lo + 1] * a
        }
        let uImp = interp(su, tImp), wImp = interp(sw, tImp)

        // ---- Phases ----
        var topIdx = first
        for k in first...max(first, impIdx) where su[k] < su[topIdx] { topIdx = k }
        var finishIdx = impIdx
        for k in impIdx...last where su[k] > su[finishIdx] { finishIdx = k }
        let startTol = 3.0
        var startIdx = first
        for k in first...topIdx where Vec2(su[k] - su[first], sw[k] - sw[first]).length > startTol { startIdx = max(first, k - 1); break }
        m.startTime = times[startIdx]
        m.topTime = times[topIdx]

        // ---- Face ----
        m.faceAtAddress = faceDeg(first)
        m.faceAtTop = faceDeg(topIdx)
        m.faceAtImpact = interp((0..<n).map(faceDeg), tImp)
        m.faceAtFinish = faceDeg(finishIdx)
        m.faceRotationBackswing = m.faceAtTop! - m.faceAtAddress!
        m.faceRotationForward = m.faceAtImpact! - m.faceAtTop!
        m.faceClosingRate = interp(vd, tImp) * deg

        // ---- Path ----
        let uSpeedImp = interp(vu, tImp), wSpeedImp = interp(vw, tImp)
        if uSpeedImp > 1 { m.pathAtImpact = atan2(wSpeedImp, uSpeedImp) * deg }
        var zoneU: [Double] = [], zoneW: [Double] = [], zoneF: [Double] = []
        for k in topIdx...max(topIdx, finishIdx) where abs(su[k] - uImp) <= 40 && times[k] >= times[topIdx] {
            zoneU.append(su[k]); zoneW.append(sw[k]); zoneF.append(faceDeg(k))
        }
        if zoneU.count >= 3, let fit = slope(zoneU, zoneW) {
            m.pathImpactZone = atan(fit.0) * deg
            m.faceImpactZoneAvg = mean(zoneF)
            m.faceStability = stdDev(zoneF)
        }
        if let f = m.faceAtImpact, let p = m.pathImpactZone ?? m.pathAtImpact { m.faceToPath = f - p }

        // ---- Lengths, tempo ----
        m.backswingLength = max(0, uImp - su[topIdx])
        m.followLength = max(0, su[finishIdx] - uImp)
        if let b = m.backswingLength, b > 1, let f = m.followLength { m.lengthRatio = f / b }
        m.backswingTime = times[topIdx] - times[startIdx]
        m.forwardTime = tImp - times[topIdx]
        if let f = m.forwardTime, f > 0.01, let b = m.backswingTime { m.tempoRatio = b / f }
        m.totalTime = times[finishIdx] - times[startIdx]

        // ---- Arc ----
        let chord = su[finishIdx] - su[topIdx]
        if chord > 30 {
            let wChord = sw[topIdx] + (sw[finishIdx] - sw[topIdx]) * (uImp - su[topIdx]) / chord
            let h = wImp - wChord
            m.arcDepth = h
            if abs(h) > 2 { m.arcRadius = chord * chord / (8 * abs(h)) + abs(h) / 2 }
            m.strokeType = abs(h) < 4 ? "Straight-back-straight-through" : (h > 0 ? "Arc (inside-square-inside)" : "Reverse arc")
        }
        // Head line against the ball.
        if let b0 { m.impactLineOffset = wImp - b0.y; m.impactPoint = b0 } else { m.impactPoint = Vec2(uImp, wImp) }

        // ---- Speed ----
        m.headSpeedImpact = interp(speed, tImp)
        let fwd = topIdx...max(topIdx, finishIdx)
        if let pk = fwd.max(by: { speed[$0] < speed[$1] }) {
            m.peakHeadSpeed = speed[pk]
            m.peakSpeedFromImpact = su[pk] - uImp
        }
        let before = interp(speed, tImp - 0.05)
        m.accelerationAtImpact = (m.headSpeedImpact! - before) / 0.05
        if let pk = m.peakHeadSpeed, pk > 0.05 { m.speedLossPercent = max(0, (pk - m.headSpeedImpact!) / pk * 100) }

        // ---- Strike location along the face ----
        let heelImp = interpPoint(heelTrack: model[0]!, centre: (su, sw), delta: sd, t: tImp, times: times, dt: dt)
        let toeImp = interpPoint(heelTrack: model[1]!, centre: (su, sw), delta: sd, t: tImp, times: times, dt: dt)
        let faceDir = (toeImp - heelImp).unit
        let faceCentre = (heelImp + toeImp) / 2
        if let b0 { m.impactOffset = (b0 - faceCentre).dot(faceDir) }

        // ---- Ball ----
        if let bv = ballVel {
            let sp = bv.length / 1000
            m.ballSpeed = sp
            if let h = m.headSpeedImpact, h > 0.05 { m.smashFactor = sp / h }
            m.startLineAway = atan2(bv.y, bv.x) * deg
            if let f = m.faceAtImpact, abs(f) > 0.4, let s = m.startLineAway { m.startLineFaceRatio = s / f * 100 }
        }
        m.ballTrace = ball.compactMap { $0 }.filter { _ in true }

        // ---- Trace for plotting ----
        for k in first...last {
            let d = sd[k]
            let c = Vec2(su[k], sw[k])
            m.trace.append(TracePoint(t: times[k] - times[0], u: c.x, w: c.y, face: faceDeg(k), speed: speed[k],
                                      heel: c + model[0]!.rotated(d), toe: c + model[1]!.rotated(d)))
        }
        m.impactTime -= times[0]; m.topTime -= times[0]; m.startTime -= times[0]
        m.score = score(m)
        return m
    }

    // MARK: Helpers

    private func interpPoint(heelTrack mp: Vec2, centre: ([Double], [Double]), delta: [Double], t: Double, times: [Double], dt: Double) -> Vec2 {
        let n = times.count
        let f = (t - times[0]) / dt
        let lo = min(max(Int(f.rounded(.down)), 0), n - 2)
        let a = min(max(f - Double(lo), 0), 1)
        let c = Vec2(centre.0[lo] * (1 - a) + centre.0[lo + 1] * a, centre.1[lo] * (1 - a) + centre.1[lo + 1] * a)
        let d = delta[lo] * (1 - a) + delta[lo + 1] * a
        return c + mp.rotated(d)
    }

    /// Savitzky-Golay (quadratic, 7-point) smoothing; edges are left untouched.
    private func smooth(_ a: [Double]) -> [Double] {
        let c: [Double] = [-2, 3, 6, 7, 6, 3, -2].map { $0 / 21 }
        var out = a
        guard a.count >= 7 else { return a }
        for i in 3..<(a.count - 3) {
            var s = 0.0
            for k in 0..<7 { s += c[k] * a[i - 3 + k] }
            out[i] = s
        }
        return out
    }

    /// First derivative per second (SG 7-point; central differences at the edges).
    private func derivative(_ a: [Double], _ dt: Double) -> [Double] {
        var out = [Double](repeating: 0, count: a.count)
        guard a.count >= 7 else { return out }
        for i in 0..<a.count {
            if i >= 3, i < a.count - 3 {
                var s = 0.0
                for k in -3...3 { s += Double(k) * a[i + k] }
                out[i] = s / 28 / dt
            } else {
                let lo = max(0, i - 1), hi = min(a.count - 1, i + 1)
                out[i] = (a[hi] - a[lo]) / (Double(hi - lo) * dt)
            }
        }
        return out
    }

    /// Linear regression y = a x + b. Returns (slope, intercept).
    private func slope(_ x: [Double], _ y: [Double]) -> (Double, Double)? {
        guard x.count >= 2 else { return nil }
        let mx = mean(x), my = mean(y)
        var sxx = 0.0, sxy = 0.0
        for i in 0..<x.count { sxx += (x[i] - mx) * (x[i] - mx); sxy += (x[i] - mx) * (y[i] - my) }
        guard sxx > 1e-12 else { return nil }
        let a = sxy / sxx
        return (a, my - a * mx)
    }

    private func score(_ m: StrokeMetrics) -> Double? {
        var total = 0.0, weight = 0.0
        func add(_ value: Double?, _ w: Double, _ f: (Double) -> Double) {
            guard let v = value else { return }
            total += max(0, min(1, f(v))) * w; weight += w
        }
        add(m.faceAtImpact, 35) { 1 - abs($0) / 3 }
        add(m.pathImpactZone ?? m.pathAtImpact, 15) { 1 - abs($0) / 6 }
        add(m.impactOffset, 20) { 1 - abs($0) / 20 }
        add(m.tempoRatio, 10) { 1 - abs($0 - 2) / 1.5 }
        add(m.accelerationAtImpact, 10) { $0 >= -0.2 ? 1 : 1 - (-0.2 - $0) / 2 }
        add(m.startLineAway, 10) { 1 - abs($0) / 3 }
        guard weight > 0 else { return nil }
        return total / weight * 100
    }
}
