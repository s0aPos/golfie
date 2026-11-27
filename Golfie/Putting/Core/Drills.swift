import Foundation

/// A measurable quantity a drill can test.
enum DrillMetric: String, CaseIterable {
    case face, faceStability, faceRotation, path, faceToPath, startLine, strike, lineMiss
    case headSpeed, ballSpeed, smash, accel, speedLoss
    case tempo, backMs, forwardMs, backBeats, forwardBeats
    case backLen, followLen, lengthRatio, arc

    var name: String {
        switch self {
        case .face: return "Face angle at impact"
        case .faceStability: return "Face stability"
        case .faceRotation: return "Face rotation in backswing"
        case .path: return "Path"
        case .faceToPath: return "Face to path"
        case .startLine: return "Start line"
        case .strike: return "Strike location"
        case .lineMiss: return "Head line vs ball"
        case .headSpeed: return "Putter speed"
        case .ballSpeed: return "Ball speed"
        case .smash: return "Smash factor"
        case .accel: return "Acceleration"
        case .speedLoss: return "Speed lost before impact"
        case .tempo: return "Tempo ratio"
        case .backMs: return "Backswing time"
        case .forwardMs: return "Forward time"
        case .backBeats: return "Backswing beats"
        case .forwardBeats: return "Forward beats"
        case .backLen: return "Backswing length"
        case .followLen: return "Follow-through length"
        case .lengthRatio: return "Through / back length"
        case .arc: return "Arc depth"
        }
    }

    var unit: String {
        switch self {
        case .face, .faceStability, .faceRotation, .path, .faceToPath, .startLine: return "°"
        case .strike, .lineMiss, .backLen, .followLen, .arc: return " mm"
        case .headSpeed, .ballSpeed: return " m/s"
        case .accel: return " m/s²"
        case .speedLoss: return "%"
        case .backMs, .forwardMs: return " ms"
        case .backBeats, .forwardBeats: return " beats"
        default: return ""
        }
    }

    var decimals: Int {
        switch self {
        case .backLen, .followLen, .backMs, .forwardMs, .speedLoss: return 0
        case .smash, .lengthRatio, .tempo, .headSpeed, .ballSpeed, .faceStability: return 2
        default: return 1
        }
    }

    func value(_ m: StrokeMetrics) -> Double? {
        switch self {
        case .face: return m.faceAtImpact
        case .faceStability: return m.faceStability
        case .faceRotation: return m.faceRotationBackswing
        case .path: return m.pathImpactZone ?? m.pathAtImpact
        case .faceToPath: return m.faceToPath
        case .startLine: return m.startLineAway
        case .strike: return m.impactOffset
        case .lineMiss: return m.impactLineOffset
        case .headSpeed: return m.headSpeedImpact
        case .ballSpeed: return m.ballSpeed
        case .smash: return m.smashFactor
        case .accel: return m.accelerationAtImpact
        case .speedLoss: return m.speedLossPercent
        case .tempo: return m.tempoRatio
        case .backMs: return m.backswingTime.map { $0 * 1000 }
        case .forwardMs: return m.forwardTime.map { $0 * 1000 }
        case .backBeats: return m.backBeats
        case .forwardBeats: return m.forwardBeats
        case .backLen: return m.backswingLength
        case .followLen: return m.followLength
        case .lengthRatio: return m.lengthRatio
        case .arc: return m.arcDepth
        }
    }
}

/// One pass/fail test.
struct Criterion {
    enum Rule {
        case within(Double)              // |value| <= x
        case atMost(Double)
        case atLeast(Double)
        case between(Double, Double)
        case near(Double, Double)        // value within target +- tolerance
    }
    let metric: DrillMetric
    let rule: Rule
    var requiresBall = false

    var target: String {
        let u = metric.unit
        func f(_ v: Double) -> String { String(format: "%.\(metric.decimals)f", v) }
        switch rule {
        case .within(let x): return "within ±\(f(x))\(u)"
        case .atMost(let x): return "≤ \(f(x))\(u)"
        case .atLeast(let x): return "≥ \(f(x))\(u)"
        case .between(let a, let b): return "\(f(a))–\(f(b))\(u)"
        case .near(let t, let tol): return "\(f(t))\(u) ± \(f(tol))"
        }
    }

    func passes(_ v: Double) -> Bool {
        switch rule {
        case .within(let x): return abs(v) <= x
        case .atMost(let x): return v <= x
        case .atLeast(let x): return v >= x
        case .between(let a, let b): return v >= a && v <= b
        case .near(let t, let tol): return abs(v - t) <= tol
        }
    }
}

struct CriterionResult: Identifiable {
    let id = UUID()
    let criterion: Criterion
    let value: Double?
    var passed: Bool { value.map(criterion.passes) ?? false }
    var valueText: String {
        guard let v = value else { return "not measured" }
        return String(format: "%.\(criterion.metric.decimals)f", v) + criterion.metric.unit
    }
}

struct DrillStep {
    var title: String
    var criteria: [Criterion]
}

enum DrillCategory: String, CaseIterable, Identifiable {
    case face = "Face control", path = "Path & arc", strike = "Strike", tempo = "Tempo & rhythm"
    case speed = "Distance control", combo = "Combination & pressure"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .face: return "square.split.2x1"
        case .path: return "point.topleft.down.curvedto.point.bottomright.up"
        case .strike: return "scope"
        case .tempo: return "metronome"
        case .speed: return "speedometer"
        case .combo: return "flame"
        }
    }
}

struct Drill: Identifiable {
    let id: String
    let name: String
    let category: DrillCategory
    let level: Int                      // 1 easy ... 3 hard
    let blurb: String
    let howTo: String
    var steps: [DrillStep]              // attempts rotate through the steps
    var passesNeeded = 3
    var maxAttempts = 10
    var consecutive = false
    var metronome: (bpm: Double, back: Int, forward: Int)? = nil

    func step(forAttempt i: Int) -> DrillStep { steps[i % steps.count] }

    func evaluate(_ m: StrokeMetrics, attempt: Int) -> [CriterionResult] {
        step(forAttempt: attempt).criteria.map { c in
            CriterionResult(criterion: c, value: (c.requiresBall && !m.ballDetected) ? nil : c.metric.value(m))
        }
    }
}

enum DrillCatalog {
    private static func c(_ m: DrillMetric, _ r: Criterion.Rule, ball: Bool = false) -> Criterion { Criterion(metric: m, rule: r, requiresBall: ball) }

    static let all: [Drill] = [
        // ---- Face control ----
        Drill(id: "square-face", name: "Square Face", category: .face, level: 1,
              blurb: "Deliver the face square to the target line.",
              howTo: "Roll 3-footers at a spot. Feel the face stay still and aimed at the target through impact.",
              steps: [DrillStep(title: "Face within 1°", criteria: [c(.face, .within(1.0)), c(.startLine, .within(1.5), ball: true)])]),
        Drill(id: "razor-face", name: "Razor Face", category: .face, level: 3,
              blurb: "Tour-level face control: within half a degree.",
              howTo: "Same as Square Face, but tighter. Slow down and trust the setup.",
              steps: [DrillStep(title: "Face within 0.5°", criteria: [c(.face, .within(0.5)), c(.faceStability, .atMost(0.5))])], passesNeeded: 3, maxAttempts: 15),
        Drill(id: "quiet-face", name: "Quiet Face", category: .face, level: 2,
              blurb: "Stop the face from twisting during the stroke.",
              howTo: "Let the shoulders rock the putter. Don't roll your wrists. The face should barely rotate going back.",
              steps: [DrillStep(title: "Little face rotation", criteria: [c(.faceRotation, .within(1.5)), c(.faceStability, .atMost(0.6))])]),
        Drill(id: "open-closed", name: "Open / Closed Switch", category: .face, level: 2,
              blurb: "Prove you can shape the face on demand.",
              howTo: "Alternate attempts: first deliver the face slightly OPEN, then slightly CLOSED. Feel and measure the difference.",
              steps: [DrillStep(title: "Face 1.5°–3.5° open", criteria: [c(.face, .between(1.5, 3.5))]),
                      DrillStep(title: "Face 1.5°–3.5° closed", criteria: [c(.face, .between(-3.5, -1.5))])],
              passesNeeded: 4, maxAttempts: 14),
        Drill(id: "start-line", name: "Start Line Laser", category: .face, level: 2,
              blurb: "Start the ball exactly on target.",
              howTo: "Pick a target at the end of the mat. Start the ball on the line.",
              steps: [DrillStep(title: "Start line within 1°", criteria: [c(.startLine, .within(1.0), ball: true), c(.face, .within(1.2))])]),

        // ---- Path & arc ----
        Drill(id: "straight-path", name: "Straight Back, Straight Through", category: .path, level: 2,
              blurb: "A square-to-square, near-straight stroke.",
              howTo: "Keep the head moving along the target line with very little arc.",
              steps: [DrillStep(title: "Straight path", criteria: [c(.path, .within(1.0)), c(.arc, .within(5))])]),
        Drill(id: "gentle-arc", name: "Gentle Arc", category: .path, level: 2,
              blurb: "A natural inside-square-inside arc.",
              howTo: "Let the putter swing slightly inside going back and through, with the face following the arc.",
              steps: [DrillStep(title: "Arc 6–25 mm, path near square", criteria: [c(.arc, .between(6, 25)), c(.path, .within(1.5)), c(.faceToPath, .within(1.0))])]),
        Drill(id: "face-to-path", name: "Face-to-Path Match", category: .path, level: 3,
              blurb: "Match face and path so the ball starts and rolls true.",
              howTo: "Whatever path you swing, make the face match it at impact.",
              steps: [DrillStep(title: "Face to path within 0.7°", criteria: [c(.faceToPath, .within(0.7)), c(.face, .within(1.5))])]),
        Drill(id: "line-through-ball", name: "Line Through the Ball", category: .path, level: 1,
              blurb: "Swing the head directly through the ball.",
              howTo: "Set up a centred ball. The head should travel straight through its centre.",
              steps: [DrillStep(title: "Head line within 4 mm", criteria: [c(.lineMiss, .within(4.0), ball: true), c(.path, .within(2.5))])]),
        Drill(id: "in-to-out", name: "Inside-Out Feel", category: .path, level: 2,
              blurb: "Feel and prove a slightly in-to-out path.",
              howTo: "Swing back slightly inside and through toward the target. Keep the face square.",
              steps: [DrillStep(title: "Path 1°–3° in-to-out", criteria: [c(.path, .between(1.0, 3.0)), c(.face, .within(1.5))])]),
        Drill(id: "out-to-in-fix", name: "Fix the Pull", category: .path, level: 2,
              blurb: "Cure an out-to-in cut stroke.",
              howTo: "Imagine the putter going back on the line, then slightly inside through impact.",
              steps: [DrillStep(title: "Path not out-to-in", criteria: [c(.path, .atLeast(-0.5)), c(.face, .within(1.5))])]),

        // ---- Strike ----
        Drill(id: "centre-strike", name: "Sweet-Spot Strike", category: .strike, level: 1,
              blurb: "Strike the ball on the centre of the face.",
              howTo: "Look at the ball, listen for a pure sound. Aim for within 3 mm of centre.",
              steps: [DrillStep(title: "Within 3 mm of centre", criteria: [c(.strike, .within(3.0), ball: true)])], passesNeeded: 4),
        Drill(id: "pure-roll", name: "Pure Roll", category: .strike, level: 2,
              blurb: "Centred strike with a good energy transfer.",
              howTo: "Strike the centre and keep the putter accelerating.",
              steps: [DrillStep(title: "Centred and efficient", criteria: [c(.strike, .within(4.0), ball: true), c(.smash, .atLeast(1.35), ball: true), c(.accel, .atLeast(-0.3))])]),
        Drill(id: "heel-toe", name: "Heel / Toe Awareness", category: .strike, level: 3,
              blurb: "Deliberately hit toward the toe, then the heel.",
              howTo: "Alternate. Toe attempts: strike 5–10 mm toward the toe. Heel attempts: 5–10 mm toward the heel.",
              steps: [DrillStep(title: "Toe strike (5–10 mm)", criteria: [c(.strike, .between(5, 10), ball: true)]),
                      DrillStep(title: "Heel strike (5–10 mm)", criteria: [c(.strike, .between(-10, -5), ball: true)])],
              passesNeeded: 4, maxAttempts: 14),

        // ---- Tempo ----
        Drill(id: "tempo-2-1", name: "Classic 2:1 Tempo", category: .tempo, level: 1,
              blurb: "The widely used 2:1 backswing-to-through rhythm.",
              howTo: "Turn the metronome on. Start on the accent, reach the top on beat 2, hit the ball on the next accent.",
              steps: [DrillStep(title: "Tempo 1.7–2.3 : 1", criteria: [c(.tempo, .between(1.7, 2.3)), c(.backBeats, .near(2, 0.3)), c(.forwardBeats, .near(1, 0.2))])],
              metronome: (80, 2, 1)),
        Drill(id: "tempo-3-1", name: "Slow 3:1 Tempo", category: .tempo, level: 2,
              blurb: "A slower, smoother 3:1 rhythm.",
              howTo: "Three beats back, one beat through. Keep it silky.",
              steps: [DrillStep(title: "Tempo 2.6–3.4 : 1", criteria: [c(.tempo, .between(2.6, 3.4)), c(.backBeats, .near(3, 0.4)), c(.forwardBeats, .near(1, 0.25))])],
              metronome: (80, 3, 1)),
        Drill(id: "tempo-1-1", name: "Even 1:1 Pendulum", category: .tempo, level: 2,
              blurb: "Equal time back and through.",
              howTo: "Back on beat 1, through on beat 2. Rock like a pendulum.",
              steps: [DrillStep(title: "Tempo 0.8–1.3 : 1", criteria: [c(.tempo, .between(0.8, 1.3)), c(.backBeats, .near(1, 0.25)), c(.forwardBeats, .near(1, 0.25))])],
              metronome: (90, 1, 1)),
        Drill(id: "tempo-ladder", name: "Tempo Ladder", category: .tempo, level: 3,
              blurb: "Change tempo on demand: slow, medium, fast.",
              howTo: "Turn the metronome off. Each attempt has a target backswing time. Feel the rhythm.",
              steps: [DrillStep(title: "Slow: backswing 800–1100 ms", criteria: [c(.backMs, .between(800, 1100))]),
                      DrillStep(title: "Medium: backswing 550–750 ms", criteria: [c(.backMs, .between(550, 750))]),
                      DrillStep(title: "Fast: backswing 350–500 ms", criteria: [c(.backMs, .between(350, 500))])],
              passesNeeded: 6, maxAttempts: 18),
        Drill(id: "smooth-accel", name: "Smooth Acceleration", category: .tempo, level: 2,
              blurb: "Never decelerate into the ball.",
              howTo: "Build speed gradually. The putter should still be speeding up (or steady) at impact.",
              steps: [DrillStep(title: "No deceleration", criteria: [c(.accel, .atLeast(-0.2)), c(.speedLoss, .atMost(8))])]),

        // ---- Distance control ----
        Drill(id: "short-putt", name: "3-Foot Confidence", category: .speed, level: 1,
              blurb: "Firm, repeatable speed on short putts.",
              howTo: "Keep a compact backswing and a positive stroke.",
              steps: [DrillStep(title: "Putter speed 0.7–1.1 m/s", criteria: [c(.headSpeed, .between(0.7, 1.1)), c(.backLen, .between(50, 120))])]),
        Drill(id: "mid-putt", name: "10-Footers", category: .speed, level: 1,
              blurb: "Mid-range pace.",
              howTo: "Add length to the backswing and keep the tempo the same.",
              steps: [DrillStep(title: "Putter speed 1.1–1.6 m/s", criteria: [c(.headSpeed, .between(1.1, 1.6)), c(.backLen, .between(100, 200))])]),
        Drill(id: "lag-putt", name: "Lag Putt Pace", category: .speed, level: 2,
              blurb: "Long-putt speed with a controlled stroke.",
              howTo: "A longer, slower swing. Keep the face square and the tempo smooth.",
              steps: [DrillStep(title: "Putter speed 1.6–2.4 m/s", criteria: [c(.headSpeed, .between(1.6, 2.4)), c(.backLen, .between(180, 320)), c(.face, .within(1.5))])]),
        Drill(id: "distance-ladder", name: "Distance Ladder", category: .speed, level: 3,
              blurb: "Hit short, medium and long backswing lengths on demand.",
              howTo: "Each attempt has a target backswing length. Match it while keeping the tempo steady.",
              steps: [DrillStep(title: "Short: backswing 70–110 mm", criteria: [c(.backLen, .between(70, 110))]),
                      DrillStep(title: "Medium: backswing 130–170 mm", criteria: [c(.backLen, .between(130, 170))]),
                      DrillStep(title: "Long: backswing 200–260 mm", criteria: [c(.backLen, .between(200, 260))])],
              passesNeeded: 6, maxAttempts: 18),
        Drill(id: "through-back", name: "Through ≥ Back", category: .speed, level: 2,
              blurb: "Follow-through at least as long as the backswing.",
              howTo: "Finish the stroke. Don't stop short after impact.",
              steps: [DrillStep(title: "Through/back ratio 1.0–1.5", criteria: [c(.lengthRatio, .between(1.0, 1.5)), c(.accel, .atLeast(-0.3))])]),

        // ---- Combination ----
        Drill(id: "pressure-five", name: "Pressure Five", category: .combo, level: 3,
              blurb: "Five perfect strokes in a row.",
              howTo: "Face, path and strike must all pass. A miss resets the streak.",
              steps: [DrillStep(title: "Face, path and strike", criteria: [c(.face, .within(1.0)), c(.path, .within(1.5)), c(.strike, .within(4.0), ball: true)])],
              passesNeeded: 5, maxAttempts: 25, consecutive: true),
        Drill(id: "complete-stroke", name: "Complete Stroke", category: .combo, level: 3,
              blurb: "Face, path, strike, tempo and acceleration together.",
              howTo: "Use the 2:1 metronome. Everything has to line up.",
              steps: [DrillStep(title: "The full package", criteria: [c(.face, .within(1.0)), c(.faceToPath, .within(1.2)), c(.strike, .within(4.0), ball: true), c(.tempo, .between(1.7, 2.3)), c(.accel, .atLeast(-0.3))])],
              passesNeeded: 3, maxAttempts: 20, metronome: (80, 2, 1)),
        Drill(id: "start-and-strike", name: "Start & Strike", category: .combo, level: 2,
              blurb: "Start line and contact together.",
              howTo: "Aim at a mark and pay attention to both where the ball starts and where you hit it.",
              steps: [DrillStep(title: "Start line + centre contact", criteria: [c(.startLine, .within(1.0), ball: true), c(.strike, .within(4.0), ball: true)])]),
        Drill(id: "consistency-test", name: "Consistency Test", category: .combo, level: 2,
              blurb: "Repeat the same stroke over and over.",
              howTo: "Same backswing length and tempo every time.",
              steps: [DrillStep(title: "Repeatable stroke", criteria: [c(.backLen, .between(110, 170)), c(.tempo, .between(1.6, 2.6)), c(.face, .within(1.5))])],
              passesNeeded: 5, maxAttempts: 15)
    ]

    static func drill(id: String) -> Drill? { all.first { $0.id == id } }
}
