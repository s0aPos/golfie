import Foundation
import Observation

// MARK: - Drill vocabulary

enum DrillGroup: String, CaseIterable, Identifiable, Codable {
    case driver = "Driver", irons = "Irons", wedges = "Wedges", chipping = "Chipping", bunker = "Bunker", putting = "Putting"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .driver: "figure.golf"
        case .irons: "line.diagonal"
        case .wedges: "scope"
        case .chipping: "arrow.up.forward"
        case .bunker: "beach.umbrella"
        case .putting: "circle.circle"
        }
    }
}

enum DrillFocus: String, CaseIterable, Identifiable, Codable {
    case path = "Path", strike = "Strike", face = "Face", tempo = "Tempo", sequencing = "Sequencing",
         rotation = "Rotation", alignment = "Alignment", distance = "Distance control", trajectory = "Trajectory",
         startLine = "Start line", pressure = "Pressure game"
    var id: String { rawValue }
}

enum DrillPlace: String, Codable {
    case range = "Range", greenside = "Short-game area", green = "Practice green", bunker = "Bunker", home = "Home or range"
}

/// The three versions of every drill.
enum DrillLevel: String, CaseIterable, Identifiable, Codable {
    case easier, standard, harder
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// How a drill is measured.
enum DrillScoring: Hashable, Codable {
    /// "Made X of Y". `attempts` is the usual number per session.
    case rate(attempts: Int)
    /// A single number, e.g. a streak or a game score.
    case score(unit: String, higherIsBetter: Bool)
    /// Nothing to count; just record that you did it.
    case done

    var prompt: String {
        switch self {
        case .rate: "How many did you make?"
        case .score(let unit, _): "Score (\(unit))"
        case .done: "Nothing to count for this drill. Just log that you did it."
        }
    }

    // {"type":"rate","attempts":10} · {"type":"score","unit":"strokes","higherIsBetter":false} · {"type":"done"}
    private enum K: String, CodingKey { case type, attempts, unit, higherIsBetter }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        switch try c.decode(String.self, forKey: .type) {
        case "rate": self = .rate(attempts: try c.decode(Int.self, forKey: .attempts))
        case "score": self = .score(unit: try c.decode(String.self, forKey: .unit),
                                    higherIsBetter: try c.decode(Bool.self, forKey: .higherIsBetter))
        default: self = .done
        }
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        switch self {
        case .rate(let n): try c.encode("rate", forKey: .type); try c.encode(n, forKey: .attempts)
        case .score(let u, let h): try c.encode("score", forKey: .type); try c.encode(u, forKey: .unit); try c.encode(h, forKey: .higherIsBetter)
        case .done: try c.encode("done", forKey: .type)
        }
    }
}

/// An easier or harder version of a drill.
struct Progression: Codable, Hashable {
    var level: DrillLevel
    var name: String        // e.g. "Half speed"
    var change: String      // what's different at this level
    var goal: String        // the target at this level
    var attempts: Int?      // overrides the drill's attempts for rate drills
}

struct Mistake: Codable, Hashable {
    var mistake: String
    var fix: String
}

// MARK: - Camera support

enum CameraView: String, Codable, CaseIterable, Identifiable {
    case faceOn, downTheLine
    var id: String { rawValue }
    var label: String { self == .faceOn ? "Face-on" : "Down-the-line" }
    var setup: String {
        switch self {
        case .faceOn: "Put the phone on a tripod at hip height, 3–4 m in front of you, facing your chest. Your whole body and club should fit in the frame."
        case .downTheLine: "Put the phone on a tripod at hip height, 3–4 m behind you, on your target line, looking at your back. Your whole body and club should fit in the frame."
        }
    }
}

/// A body-pose measurement the camera can take on each swing.
enum PoseMetric: String, Codable, CaseIterable, Identifiable {
    case headSway, hipSlide, leadWeightShift, finishBalance, tempoRatio, earlyExtension, spineAngleChange, headHeightChange
    var id: String { rawValue }
    var label: String {
        switch self {
        case .headSway: "Head sway"
        case .hipSlide: "Hip slide"
        case .leadWeightShift: "Weight shift to lead side"
        case .finishBalance: "Finish balance"
        case .tempoRatio: "Tempo (back : down)"
        case .earlyExtension: "Early extension"
        case .spineAngleChange: "Spine angle change"
        case .headHeightChange: "Head height change"
        }
    }
    var unit: String {
        switch self {
        case .headSway, .hipSlide, .leadWeightShift, .earlyExtension, .headHeightChange: "%"
        case .finishBalance: "/100"
        case .tempoRatio: ":1"
        case .spineAngleChange: "°"
        }
    }
    /// Which camera position the metric needs.
    var view: CameraView {
        switch self {
        case .headSway, .hipSlide, .leadWeightShift, .finishBalance, .tempoRatio: .faceOn
        case .earlyExtension, .spineAngleChange, .headHeightChange: .downTheLine
        }
    }
    var explanation: String {
        switch self {
        case .headSway: "How far your head moves sideways from address to impact, as a % of shoulder width."
        case .hipSlide: "How far your hips slide sideways in the backswing, as a % of shoulder width."
        case .leadWeightShift: "How far your hips finish toward the target, as a % of shoulder width."
        case .finishBalance: "How still you hold your finish for two seconds. 100 is rock solid."
        case .tempoRatio: "Backswing time divided by downswing time. Tour players average about 3:1."
        case .earlyExtension: "How far your hips move toward the ball by impact, as a % of torso length."
        case .spineAngleChange: "How much your forward bend changes from address to impact."
        case .headHeightChange: "How much your head rises or dips by impact, as a % of torso length."
        }
    }
}

struct PoseCheck: Codable, Hashable {
    var metric: PoseMetric
    var max: Double?
    var min: Double?

    func passes(_ v: Double) -> Bool {
        if let max, v > max { return false }
        if let min, v < min { return false }
        return true
    }
    var target: String {
        func f(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1))) }
        switch (min, max) {
        case let (lo?, hi?): return "\(f(lo))–\(f(hi))\(metric.unit)"
        case let (nil, hi?): return "≤ \(f(hi))\(metric.unit)"
        case let (lo?, nil): return "≥ \(f(lo))\(metric.unit)"
        default: return "—"
        }
    }
}

/// A Putting Lab test, by the name of a Putting Lab metric (see `DrillMetric` in Putting/Core/Drills.swift).
struct PuttCheck: Codable, Hashable {
    var metric: String          // e.g. "face", "startLine", "path", "tempo"
    var within: Double?         // |value| ≤ within
    var min: Double?
    var max: Double?
    var requiresBall: Bool?
}

struct DrillCamera: Codable, Hashable {
    enum Mode: String, Codable { case pose, putting, review }
    var mode: Mode
    var view: CameraView?
    var checks: [PoseCheck]?
    var putting: [PuttCheck]?
    var note: String?           // what to look for when reviewing video
}

// MARK: - Drill

struct GolfDrill: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var group: DrillGroup
    var focus: [DrillFocus]
    var level: Int                 // 1 beginner … 3 advanced
    var minutes: Int
    var place: DrillPlace
    var equipment: [String]
    var summary: String            // one line for the list
    var why: String                // what it fixes
    var steps: [String]
    var goal: String               // how to score it / when you've got it
    var tips: [String]
    var diagram: DrillDiagram
    var scoring: DrillScoring = .rate(attempts: 10)
    var progressions: [Progression] = []
    var mistakes: [Mistake] = []
    var feel: String = ""          // what good looks and feels like
    var moveOnWhen: String = ""    // when to step up a level
    var faults: [String] = []      // fault ids this drill helps fix
    var camera: DrillCamera? = nil

    func progression(_ l: DrillLevel) -> Progression? { progressions.first { $0.level == l } }

    /// Goal text for a level (the standard goal when the level has none).
    func goal(for l: DrillLevel) -> String { progression(l)?.goal ?? goal }

    /// Scoring with the level's attempts applied.
    func scoring(for l: DrillLevel) -> DrillScoring {
        if case .rate(let n) = scoring { return .rate(attempts: progression(l)?.attempts ?? n) }
        return scoring
    }
}

// MARK: - Faults

enum FaultGroup: String, Codable, CaseIterable, Identifiable {
    case fullSwing = "Full swing", shortGame = "Short game", bunker = "Bunker", putting = "Putting"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .fullSwing: "figure.golf"
        case .shortGame: "arrow.up.forward"
        case .bunker: "beach.umbrella"
        case .putting: "circle.circle"
        }
    }
}

struct Fault: Codable, Identifiable, Hashable {
    struct DrillRef: Codable, Hashable { var id: String; var why: String }
    struct Cause: Codable, Hashable {
        var cause: String
        var explanation: String
        var drills: [DrillRef]
    }
    var id: String
    var name: String
    var group: FaultGroup
    var summary: String
    var signs: [String]
    var causes: [Cause]

    var allDrillIDs: [String] {
        var seen = Set<String>()
        return causes.flatMap { $0.drills.map(\.id) }.filter { seen.insert($0).inserted }
    }
}

// MARK: - Plans and programs

struct PlanBlock: Codable, Hashable, Identifiable {
    var id = UUID()
    var drill: String
    var level: DrillLevel = .standard
    var minutes: Int
    var note: String? = nil

    enum CodingKeys: String, CodingKey { case drill, level, minutes, note }
}

struct PracticePlan: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var summary: String
    var place: String
    var blocks: [PlanBlock]
    var minutes: Int { blocks.reduce(0) { $0 + $1.minutes } }
}

struct ProgramWeek: Codable, Hashable {
    var title: String
    var focus: String
    var sessions: [String]       // plan ids
}

struct PracticeProgram: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var summary: String
    var level: String
    var weeks: [ProgramWeek]
    var sessionCount: Int { weeks.reduce(0) { $0 + $1.sessions.count } }
}

// MARK: - Store

/// All drill content, loaded from the bundled JSON files that the website also uses.
@Observable
final class DrillStore {
    static let shared = DrillStore()

    private(set) var drills: [GolfDrill] = []
    private(set) var faults: [Fault] = []
    private(set) var plans: [PracticePlan] = []
    private(set) var programs: [PracticeProgram] = []

    init(bundle: Bundle = .main) {
        drills = Self.load("drills", bundle)
        faults = Self.load("faults", bundle)
        plans = Self.load("plans", bundle)
        programs = Self.load("programs", bundle)
    }

    static func load<T: Decodable>(_ name: String, _ bundle: Bundle) -> [T] {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        do { return try JSONDecoder().decode([T].self, from: data) }
        catch { assertionFailure("\(name).json: \(error)"); return [] }
    }

    func drill(id: String) -> GolfDrill? { drills.first { $0.id == id } }
    func fault(id: String) -> Fault? { faults.first { $0.id == id } }
    func plan(id: String) -> PracticePlan? { plans.first { $0.id == id } }
    func program(id: String) -> PracticeProgram? { programs.first { $0.id == id } }
    func faults(fixedBy drillID: String) -> [Fault] { faults.filter { $0.allDrillIDs.contains(drillID) } }
}

/// Existing call sites read drills through this name.
enum GolfDrillCatalog {
    static var all: [GolfDrill] { DrillStore.shared.drills }
    static func drill(id: String) -> GolfDrill? { DrillStore.shared.drill(id: id) }
}
