import Foundation

enum SGCategory: String, CaseIterable, Identifiable {
    case offTheTee, approach, aroundGreen, putting
    var id: String { rawValue }
    var label: String {
        switch self {
        case .offTheTee: "Off the Tee"
        case .approach: "Approach"
        case .aroundGreen: "Around Green"
        case .putting: "Putting"
        }
    }
    var short: String {
        switch self {
        case .offTheTee: "OTT"
        case .approach: "APP"
        case .aroundGreen: "ARG"
        case .putting: "PUTT"
        }
    }
}

struct ShotSG: Hashable {
    var shot: ShotData
    var category: SGCategory
    var value: Double
}

struct RoundSG {
    var shots: [ShotSG]
    var total: Double { shots.reduce(0) { $0 + $1.value } }
    func total(_ c: SGCategory) -> Double {
        shots.filter { $0.category == c }.reduce(0) { $0 + $1.value }
    }
    var byCategory: [SGCategory: Double] {
        Dictionary(uniqueKeysWithValues: SGCategory.allCases.map { ($0, total($0)) })
    }
}

enum StrokesGained {
    static let aroundGreenYards = 30.0

    static func category(_ s: ShotData) -> SGCategory {
        if s.startLie == .green { return .putting }
        if s.startLie == .tee && s.par >= 4 { return .offTheTee }
        if s.startDist <= aroundGreenYards { return .aroundGreen }
        return .approach
    }

    /// SG = E(start) − E(end) − 1 − penalty strokes.
    static func value(_ s: ShotData, handicap: Double) -> Double {
        let start = ExpectedStrokes.value(s.startLie, s.startDist, handicap: handicap)
        let end = s.holed ? 0 : ExpectedStrokes.value(s.endLie, s.endDist, handicap: handicap)
        return start - end - 1 - Double(s.penalty)
    }

    static func evaluate(_ shots: [ShotData], handicap: Double) -> RoundSG {
        RoundSG(shots: shots.map {
            ShotSG(shot: $0, category: category($0), value: value($0, handicap: handicap))
        })
    }

    static func evaluate(_ round: Round, handicap: Double = BaselineSettings.effectiveHandicap) -> RoundSG {
        evaluate(round.shotData, handicap: handicap)
    }
}
