import Foundation
import SwiftData

enum Lie: String, Codable, CaseIterable, Identifiable {
    case tee, fairway, rough, sand, recovery, green
    var id: String { rawValue }
    var label: String {
        switch self {
        case .tee: "Tee"
        case .fairway: "Fairway"
        case .rough: "Rough"
        case .sand: "Sand"
        case .recovery: "Recovery"
        case .green: "Green"
        }
    }
    /// Green distances are in feet; everything else in yards.
    var unit: String { self == .green ? "ft" : "yd" }
}

enum Miss: String, Codable, CaseIterable, Identifiable {
    case none, left, right, short, long
    var id: String { rawValue }
    var label: String { self == .none ? "On line" : rawValue.capitalized }
}

@Model
final class Course {
    var name: String
    var createdAt: Date
    var pars: [Int]
    var yards: [Int]
    var strokeIndexes: [Int]
    var teeName: String?
    /// Legacy numeric id (never populated). Kept so existing stores migrate without a type change.
    var apiID: Int?
    /// GolfCourseAPI course id, e.g. "7k2m9qb4".
    var apiCourseID: String?
    var latitude: Double?
    var longitude: Double?
    // Full GolfCourseAPI data (all optional, so older stores migrate automatically).
    var clubName: String?
    var courseName: String?
    var address: String?
    var city: String?
    var state: String?
    var country: String?
    /// "male" or "female": which group the current tee came from (tee names can repeat across groups).
    var teeGender: String?
    /// Every tee box, encoded as JSON (`[SavedTee]`).
    var teesData: Data?
    /// The exact course-details response from the API, so no field is ever lost.
    var apiRawJSON: Data?

    init(name: String, pars: [Int], yards: [Int], strokeIndexes: [Int] = [],
         teeName: String? = nil, apiCourseID: String? = nil) {
        self.name = name
        self.createdAt = .now
        self.pars = pars
        self.yards = yards
        self.strokeIndexes = strokeIndexes
        self.teeName = teeName
        self.apiCourseID = apiCourseID
    }

    var holeCount: Int { pars.count }
    var totalPar: Int { pars.reduce(0, +) }
    var totalYards: Int { yards.reduce(0, +) }

    /// All saved tee boxes (empty for courses entered by hand).
    var tees: [SavedTee] {
        get { teesData.flatMap { try? JSONDecoder().decode([SavedTee].self, from: $0) } ?? [] }
        set { teesData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    /// The saved tee that matches the course's current scorecard, if any.
    var activeTee: SavedTee? {
        tees.first { $0.name == teeName && (teeGender == nil || $0.gender == teeGender) }
    }

    /// Makes a saved tee the course's scorecard. No network needed.
    func useTee(_ t: SavedTee) {
        pars = t.holes.map(\.par)
        yards = t.holes.map(\.yardage)
        strokeIndexes = t.holes.map(\.handicap)
        teeName = t.name
        teeGender = t.gender
    }

    var locationText: String {
        let parts = [city, state, country].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? (address ?? "") : parts.joined(separator: ", ")
    }
}

/// One tee box with its full scorecard. Stored on `Course` as JSON.
struct SavedTee: Codable, Hashable, Identifiable {
    var id: String { "\(gender)-\(name)" }
    var name: String
    var gender: String                 // "male" | "female"
    var courseRating: Double?
    var slopeRating: Int?
    var bogeyRating: Double?
    var totalYards: Int?
    var totalMeters: Int?
    var numberOfHoles: Int?
    var parTotal: Int?
    var frontCourseRating: Double?
    var frontSlopeRating: Int?
    var frontBogeyRating: Double?
    var backCourseRating: Double?
    var backSlopeRating: Int?
    var backBogeyRating: Double?
    var holes: [SavedHole]

    struct SavedHole: Codable, Hashable {
        var par: Int
        var yardage: Int
        var meters: Int?
        var handicap: Int
    }

    var genderLabel: String { gender == "female" ? "Women's" : "Men's" }
    var yardsTotal: Int { totalYards ?? holes.reduce(0) { $0 + $1.yardage } }
    var par: Int { parTotal ?? holes.reduce(0) { $0 + $1.par } }
    /// "Par 72 · 6,348 yd · 70.1 / 128"
    var summary: String {
        var parts = ["Par \(par)", "\(yardsTotal.formatted()) yd"]
        if let r = courseRating, let s = slopeRating { parts.append(String(format: "%.1f / %d", r, s)) }
        else if let r = courseRating { parts.append(String(format: "%.1f", r)) }
        return parts.joined(separator: " · ")
    }
}

@Model
final class Round {
    var date: Date
    var courseName: String
    var pars: [Int]
    var yards: [Int]
    var finished: Bool
    var notes: String
    /// Tee played, e.g. "Blue" (optional; older rounds have none).
    var teeName: String?
    @Relationship(deleteRule: .cascade, inverse: \Shot.round)
    var shots: [Shot] = []

    init(courseName: String, pars: [Int], yards: [Int], date: Date = .now) {
        self.date = date
        self.courseName = courseName
        self.pars = pars
        self.yards = yards
        self.finished = false
        self.notes = ""
    }

    var holeCount: Int { pars.count }
    var shotData: [ShotData] {
        shots.map(\.data).sorted { ($0.hole, $0.order) < ($1.hole, $1.order) }
    }
    func shots(onHole hole: Int) -> [Shot] {
        shots.filter { $0.hole == hole }.sorted { $0.order < $1.order }
    }
    var score: Int { shotData.reduce(0) { $0 + 1 + $1.penalty } }
    var parForPlayedHoles: Int {
        Set(shotData.map(\.hole)).reduce(0) { $0 + pars[$1 - 1] }
    }
}

@Model
final class Shot {
    var round: Round?
    var hole: Int
    var order: Int
    var par: Int
    var club: String
    var startLieRaw: String
    var startDist: Double
    var endLieRaw: String
    var endDist: Double
    var penalty: Int
    var missRaw: String
    var holed: Bool

    init(hole: Int, order: Int, par: Int, club: String,
         startLie: Lie, startDist: Double, endLie: Lie, endDist: Double,
         penalty: Int = 0, miss: Miss = .none, holed: Bool = false) {
        self.hole = hole
        self.order = order
        self.par = par
        self.club = club
        self.startLieRaw = startLie.rawValue
        self.startDist = startDist
        self.endLieRaw = endLie.rawValue
        self.endDist = endDist
        self.penalty = penalty
        self.missRaw = miss.rawValue
        self.holed = holed
    }

    var startLie: Lie { Lie(rawValue: startLieRaw) ?? .fairway }
    var endLie: Lie { Lie(rawValue: endLieRaw) ?? .fairway }
    var miss: Miss { Miss(rawValue: missRaw) ?? .none }

    var data: ShotData {
        ShotData(hole: hole, order: order, par: par, club: club,
                 startLie: startLie, startDist: startDist,
                 endLie: endLie, endDist: endDist,
                 penalty: penalty, miss: miss, holed: holed)
    }
}

@Model
final class Club {
    var name: String
    var sortOrder: Int
    var enabled: Bool
    init(name: String, sortOrder: Int, enabled: Bool = true) {
        self.name = name
        self.sortOrder = sortOrder
        self.enabled = enabled
    }

    static let defaultBag = ["Driver", "3 Wood", "5 Wood", "4 Hybrid", "5 Iron", "6 Iron", "7 Iron",
                             "8 Iron", "9 Iron", "PW", "GW", "SW", "LW", "Putter"]
}

/// Plain value type the engine works on (testable without SwiftData).
struct ShotData: Hashable {
    var hole: Int
    var order: Int
    var par: Int
    var club: String
    var startLie: Lie
    var startDist: Double
    var endLie: Lie
    var endDist: Double
    var penalty: Int = 0
    var miss: Miss = .none
    var holed: Bool = false
}
