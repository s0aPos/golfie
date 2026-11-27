import Foundation

/// One smoothed time step of the putter head in the stroke frame (mm, degrees).
/// u = along the target line (+ towards the target), w = across it (+ away from the golfer).
struct TracePoint: Codable {
    var t: Double
    var u: Double
    var w: Double
    var face: Double      // degrees, + = open
    var speed: Double     // m/s
    var heel: Vec2
    var toe: Vec2
}

struct StrokeMetrics: Codable {
    // Tracking
    var trackingQuality: Double = 0     // fraction of frames with >= 2 sticker detections
    var ballDetected = false
    var fps: Double = 0
    var rightSign: Double = 1           // multiply an "away from player" angle by this to get "right of target"
    var calibrationSource = ""

    // Face
    var faceAtAddress: Double?
    var faceAtTop: Double?
    var faceAtImpact: Double?
    var faceAtFinish: Double?
    var faceImpactZoneAvg: Double?
    var faceStability: Double?          // std dev (deg) over +-40 mm of impact
    var faceRotationBackswing: Double?  // address -> top
    var faceRotationForward: Double?    // top -> impact
    var faceClosingRate: Double?        // deg/s at impact (negative = closing)

    // Path
    var pathAtImpact: Double?           // instantaneous, + = in-to-out
    var pathImpactZone: Double?         // fit over +-40 mm, + = in-to-out
    var faceToPath: Double?
    var arcDepth: Double?               // mm, + = inside-square-inside
    var arcRadius: Double?
    var strokeType = ""
    var impactLineOffset: Double?       // mm the head line misses the ball centre (+ = away from golfer)

    // Strike
    var impactOffset: Double?           // mm along the face, + = toward toe
    var headSpeedImpact: Double?        // m/s
    var peakHeadSpeed: Double?
    var peakSpeedFromImpact: Double?    // mm, negative = before impact
    var accelerationAtImpact: Double?   // m/s^2
    var speedLossPercent: Double?

    // Ball
    var ballSpeed: Double?              // m/s
    var smashFactor: Double?
    var startLineAway: Double?          // degrees, + = away from golfer
    var startLineFaceRatio: Double?     // % of the face angle that the ball took

    // Length and tempo
    var backswingLength: Double?
    var followLength: Double?
    var lengthRatio: Double?            // follow / back
    var backswingTime: Double?
    var forwardTime: Double?
    var tempoRatio: Double?
    var totalTime: Double?

    var score: Double?

    // Metronome used for this stroke (if any)
    var metronomeBPM: Double?
    var metronomeBack: Int?
    var metronomeForward: Int?
    var backBeats: Double? { guard let b = metronomeBPM, let t = backswingTime else { return nil }; return t / (60 / b) }
    var forwardBeats: Double? { guard let b = metronomeBPM, let t = forwardTime else { return nil }; return t / (60 / b) }

    // Traces for plotting
    var trace: [TracePoint] = []
    var ballTrace: [Vec2] = []
    var impactTime: Double = 0
    var topTime: Double = 0
    var startTime: Double = 0
    var matLength: Double = 0
    var matWidth: Double = 0
    var impactPoint: Vec2 = .zero       // ball rest position (u, w)

    var startLineRight: Double? { startLineAway.map { $0 * rightSign } }
}
