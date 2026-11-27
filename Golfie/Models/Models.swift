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
    var apiID: Int?
    var latitude: Double?
    var longitude: Double?

    init(name: String, pars: [Int], yards: [Int], strokeIndexes: [Int] = [],
         teeName: String? = nil, apiID: Int? = nil) {
        self.name = name
        self.createdAt = .now
        self.pars = pars
        self.yards = yards
        self.strokeIndexes = strokeIndexes
        self.teeName = teeName
        self.apiID = apiID
    }

    var holeCount: Int { pars.count }
    var totalPar: Int { pars.reduce(0, +) }
    var totalYards: Int { yards.reduce(0, +) }
}

@Model
final class Round {
    var date: Date
    var courseName: String
    var pars: [Int]
    var yards: [Int]
    var finished: Bool
    var notes: String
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
