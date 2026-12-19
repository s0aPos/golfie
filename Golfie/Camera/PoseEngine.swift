import Foundation
import CoreGraphics

// Pure swing analysis from body-pose frames. No Vision or camera code here, so it can be unit tested
// with synthetic poses. Coordinates are in image-height units with y pointing up (Vision's convention,
// with x scaled by the aspect ratio so distances are the same in both directions).

enum Joint: String, CaseIterable, Codable {
    case nose, leftEye, rightEye, leftEar, rightEar, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case root, leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

struct PoseFrame: Equatable {
    var t: Double
    var joints: [Joint: CGPoint]

    subscript(_ j: Joint) -> CGPoint? { joints[j] }

    private func mid(_ a: Joint, _ b: Joint) -> CGPoint? {
        switch (joints[a], joints[b]) {
        case let (p?, q?): CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
        case let (p?, nil): p
        case let (nil, q?): q
        default: nil
        }
    }

    var head: CGPoint? { joints[.nose] ?? mid(.leftEar, .rightEar) ?? mid(.leftEye, .rightEye) }
    var hips: CGPoint? { mid(.leftHip, .rightHip) ?? joints[.root] }
    var hands: CGPoint? { mid(.leftWrist, .rightWrist) }
    var neckPoint: CGPoint? { joints[.neck] ?? mid(.leftShoulder, .rightShoulder) }
    var torso: Double? {
        guard let n = neckPoint, let h = hips else { return nil }
        return Double(hypot(n.x - h.x, n.y - h.y))
    }
    /// Forward bend of the spine from vertical, in degrees.
    var spineAngle: Double? {
        guard let n = neckPoint, let h = hips else { return nil }
        return atan2(Double(abs(n.x - h.x)), Double(n.y - h.y)) * 180 / .pi
    }
    /// Full body visible: head, hips, hands and at least one ankle.
    var isFullBody: Bool { head != nil && hips != nil && hands != nil && (joints[.leftAnkle] != nil || joints[.rightAnkle] != nil) }
}

/// The golfer's pose at address, averaged over the still frames before the takeaway.
struct AddressReference: Equatable {
    var head: CGPoint
    var hips: CGPoint
    var hands: CGPoint
    var torso: Double
    var shoulderWidth: Double
    /// +1 if the target is toward +x in the image (face-on), from which shoulder is the left one.
    var leadSign: Double
    /// +1 if the ball is toward +x (down-the-line), from where the hands hang relative to the hips.
    var ballSign: Double
    var spineAngle: Double

    init?(_ frames: [PoseFrame]) {
        func avg(_ pts: [CGPoint]) -> CGPoint? {
            guard !pts.isEmpty else { return nil }
            return CGPoint(x: pts.map(\.x).reduce(0, +) / CGFloat(pts.count), y: pts.map(\.y).reduce(0, +) / CGFloat(pts.count))
        }
        guard let head = avg(frames.compactMap(\.head)), let hips = avg(frames.compactMap(\.hips)),
              let hands = avg(frames.compactMap(\.hands)) else { return nil }
        let torsos = frames.compactMap(\.torso)
        guard !torsos.isEmpty else { return nil }
        let torso = torsos.reduce(0, +) / Double(torsos.count)
        guard torso > 0.01 else { return nil }
        self.head = head; self.hips = hips; self.hands = hands; self.torso = torso
        let widths = frames.compactMap { f -> Double? in
            guard let l = f[.leftShoulder], let r = f[.rightShoulder] else { return nil }
            return Double(hypot(l.x - r.x, l.y - r.y))
        }
        let w = widths.isEmpty ? 0 : widths.reduce(0, +) / Double(widths.count)
        // Down-the-line the shoulders overlap; fall back to torso length so % values stay sensible.
        shoulderWidth = w > torso * 0.4 ? w : torso
        let leads = frames.compactMap { f -> CGFloat? in
            guard let l = f[.leftShoulder], let r = f[.rightShoulder] else { return nil }
            return l.x - r.x
        }
        leadSign = (leads.reduce(0, +)) >= 0 ? 1 : -1
        ballSign = hands.x >= hips.x ? 1 : -1
        let angles = frames.compactMap(\.spineAngle)
        spineAngle = angles.isEmpty ? 0 : angles.reduce(0, +) / Double(angles.count)
    }
}

/// Measurements for one swing. Values are keyed by `PoseMetric` raw value so the type stays Codable.
struct SwingMetrics: Codable, Equatable {
    var takeaway: Double
    var top: Double
    var impact: Double
    var values: [String: Double]

    subscript(_ m: PoseMetric) -> Double? { values[m.rawValue] }
    var backswingTime: Double { top - takeaway }
    var downswingTime: Double { impact - top }
}

enum SwingAnalyzer {
    /// Finish window after impact used for balance and weight shift.
    static let finishWindow: ClosedRange<Double> = 0.6...2.0

    static func metrics(frames: [PoseFrame], ref: AddressReference, takeaway: Double, top: Double, impact: Double) -> SwingMetrics {
        var v: [String: Double] = [:]
        let sw = ref.shoulderWidth, torso = ref.torso
        let toImpact = frames.filter { $0.t >= takeaway && $0.t <= impact + 0.001 }
        let back = frames.filter { $0.t >= takeaway && $0.t <= top + 0.001 }
        let impactFrame = frames.min { abs($0.t - impact) < abs($1.t - impact) }

        let sway = toImpact.compactMap(\.head).map { abs(Double($0.x - ref.head.x)) / sw * 100 }
        if let m = sway.max() { v[PoseMetric.headSway.rawValue] = m }

        let slide = back.compactMap(\.hips).map { max(0, -Double($0.x - ref.hips.x) * ref.leadSign) / sw * 100 }
        if let m = slide.max() { v[PoseMetric.hipSlide.rawValue] = m }

        if top > takeaway, impact > top { v[PoseMetric.tempoRatio.rawValue] = (top - takeaway) / (impact - top) }

        // Finish: use what's there from 0.6 s after impact (at least half a second of it).
        let finish = frames.filter { $0.t >= impact + finishWindow.lowerBound && $0.t <= impact + finishWindow.upperBound }
        if let first = finish.first, let last = finish.last, last.t - first.t >= 0.5 {
            let hips = finish.compactMap(\.hips)
            if !hips.isEmpty {
                let mx = hips.map { Double($0.x) }.reduce(0, +) / Double(hips.count)
                v[PoseMetric.leadWeightShift.rawValue] = (mx - Double(ref.hips.x)) * ref.leadSign / sw * 100
            }
            let wobble = (meanDeviation(hips) + meanDeviation(finish.compactMap(\.neckPoint))) / 2 / torso * 100
            v[PoseMetric.finishBalance.rawValue] = min(100, max(0, 100 - 12 * wobble))
        }

        if let f = impactFrame {
            if let h = f.hips { v[PoseMetric.earlyExtension.rawValue] = Double(h.x - ref.hips.x) * ref.ballSign / torso * 100 }
            if let a = f.spineAngle { v[PoseMetric.spineAngleChange.rawValue] = abs(a - ref.spineAngle) }
            if let h = f.head { v[PoseMetric.headHeightChange.rawValue] = abs(Double(h.y - ref.head.y)) / torso * 100 }
        }
        return SwingMetrics(takeaway: takeaway, top: top, impact: impact, values: v)
    }

    /// Mean distance of points from their centroid.
    static func meanDeviation(_ pts: [CGPoint]) -> Double {
        guard pts.count > 1 else { return 0 }
        let cx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count), cy = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
        return pts.map { Double(hypot($0.x - cx, $0.y - cy)) }.reduce(0, +) / Double(pts.count)
    }
}

/// Finds swings in a stream of pose frames: still at address → hands rise (backswing) → top →
/// hands fall back to address height (impact) → finish. Works on live frames or a whole clip.
struct SwingDetector {
    struct Config {
        /// Hands must rise at least this far above address (× torso length) to count as a swing,
        /// so half swings count but waggles don't.
        var minTopHeight = 0.25
        var takeawayStart = 0.03
        var takeawayTrigger = 0.08
        var impactHeight = 0.08
        var stillTolerance = 0.035
        var stillDuration = 0.35
        var maxBackswing = 3.0
        var maxDownswing = 1.0
    }
    enum Phase: Equatable { case noPose, settling, address, backswing, downswing, finish }

    var config = Config()
    private(set) var phase: Phase = .noPose
    private(set) var address: AddressReference?
    private var recent: [PoseFrame] = []
    private var swing: [PoseFrame] = []
    private var takeaway = 0.0
    private var top: (t: Double, h: Double) = (0, 0)
    private var impact = 0.0
    private var lastSeen = -Double.infinity

    init(config: Config = Config()) { self.config = config }

    /// Hands height above address, in torso lengths.
    func height(_ f: PoseFrame) -> Double? {
        guard let a = address, let h = f.hands else { return nil }
        return Double(h.y - a.hands.y) / a.torso
    }

    /// Feed one frame (in time order). Returns any swings completed by it.
    mutating func ingest(_ f: PoseFrame) -> [SwingMetrics] {
        guard f.hands != nil, f.hips != nil, f.neckPoint != nil else {
            if f.t - lastSeen > 1.0, phase == .address || phase == .settling { phase = .noPose; address = nil; recent = [] }
            return []
        }
        lastSeen = f.t
        recent.append(f)
        recent.removeAll { f.t - $0.t > 1.5 }

        switch phase {
        case .noPose, .settling:
            if let ref = stillReference(at: f.t) { address = ref; phase = .address } else { phase = .settling }

        case .address:
            guard let a = address, let h = height(f) else { return [] }
            if h > config.takeawayTrigger {
                // Takeaway began at the last frame still near address height.
                let start = recent.last { (height($0) ?? 1) < config.takeawayStart }?.t ?? f.t
                takeaway = start
                swing = recent.filter { $0.t >= start - 0.5 }
                top = (f.t, h)
                phase = .backswing
            } else if let hp = f.hips, hypot(hp.x - a.hips.x, hp.y - a.hips.y) > a.torso * 0.35 {
                phase = .settling; address = nil   // walked away
            } else if let ref = stillReference(at: f.t) {
                address = ref                        // keep the reference fresh while waiting
            }

        case .backswing:
            swing.append(f)
            guard let h = height(f) else { return [] }
            if h > top.h { top = (f.t, h) }
            if top.h >= config.minTopHeight && h < top.h - max(0.1, 0.35 * top.h) {
                phase = .downswing
                if h <= config.impactHeight { markImpact(f, h) }
            } else if top.h < config.minTopHeight && h < config.takeawayStart {
                phase = .address                     // a waggle
            } else if f.t - takeaway > config.maxBackswing {
                reset()
            }

        case .downswing:
            swing.append(f)
            guard let h = height(f) else { return [] }
            if h <= config.impactHeight { markImpact(f, h) }
            else if f.t - top.t > config.maxDownswing { reset() }

        case .finish:
            swing.append(f)
            if f.t - impact >= SwingAnalyzer.finishWindow.upperBound { return [emit()] }
        }
        return []
    }

    /// End of stream: finish a swing that has passed impact.
    mutating func flush() -> [SwingMetrics] {
        guard phase == .finish, let last = swing.last, last.t - impact >= 0.3 else { return [] }
        return [emit()]
    }

    private mutating func markImpact(_ f: PoseFrame, _ h: Double) {
        // Interpolate between the previous frame and this one for a sharper impact time.
        if let prev = swing.dropLast().last, let ph = height(prev), ph > h {
            let frac = (ph - config.impactHeight) / (ph - h)
            impact = prev.t + (f.t - prev.t) * min(1, max(0, frac))
        } else {
            impact = f.t
        }
        phase = .finish
    }

    private mutating func emit() -> SwingMetrics {
        let m = SwingAnalyzer.metrics(frames: swing, ref: address!, takeaway: takeaway, top: top.t, impact: impact)
        reset()
        return m
    }

    private mutating func reset() {
        phase = .settling
        address = nil
        swing = []
        recent = recent.suffix(1)
    }

    private func stillReference(at t: Double) -> AddressReference? {
        let window = recent.filter { t - $0.t <= config.stillDuration }
        guard let first = window.first, t - first.t >= config.stillDuration * 0.85, window.count >= 4 else { return nil }
        let hands = window.compactMap(\.hands)
        guard let torso = window.last?.torso, torso > 0.01, hands.count == window.count else { return nil }
        let cx = hands.map(\.x).reduce(0, +) / CGFloat(hands.count), cy = hands.map(\.y).reduce(0, +) / CGFloat(hands.count)
        let still = hands.allSatisfy { Double(hypot($0.x - cx, $0.y - cy)) < config.stillTolerance * torso }
        // At address the hands hang below the chest.
        guard still, let n = window.last?.neckPoint, cy < n.y else { return nil }
        return AddressReference(window)
    }
}

/// Runs a whole clip's frames through the detector.
extension SwingDetector {
    static func swings(in frames: [PoseFrame], config: Config = Config()) -> [SwingMetrics] {
        var d = SwingDetector(config: config)
        var out: [SwingMetrics] = []
        for f in frames { out += d.ingest(f) }
        return out + d.flush()
    }
}

/// A rep result against a drill's checks.
struct RepResult: Identifiable, Equatable {
    var id = UUID()
    var number: Int
    var metrics: SwingMetrics
    /// nil when the drill has no automatic pass/fail (review drills, or free swing).
    var passed: Bool?
    var failedChecks: [PoseMetric]

    static func evaluate(_ m: SwingMetrics, number: Int, checks: [PoseCheck], autoScore: Bool) -> RepResult {
        let failed = checks.filter { c in m[c.metric].map { !c.passes($0) } ?? true }.map(\.metric)
        return RepResult(number: number, metrics: m, passed: autoScore && !checks.isEmpty ? failed.isEmpty : nil, failedChecks: failed)
    }
}

extension PoseMetric {
    func format(_ v: Double) -> String {
        switch self {
        case .tempoRatio: v.formatted(.number.precision(.fractionLength(1))) + ":1"
        case .finishBalance: "\(Int(v.rounded()))"
        case .spineAngleChange: "\(Int(v.rounded()))°"
        default: "\(Int(v.rounded()))%"
        }
    }
    static func forView(_ v: CameraView) -> [PoseMetric] { allCases.filter { $0.view == v } }
}
