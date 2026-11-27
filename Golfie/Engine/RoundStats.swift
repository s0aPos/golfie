import Foundation

struct HoleResult: Identifiable {
    var hole: Int
    var par: Int
    var strokes: Int
    var putts: Int
    var penalties: Int
    var fairwayHit: Bool?      // nil on par 3
    var teeMiss: Miss?
    var gir: Bool
    var completed: Bool
    var id: Int { hole }
    var toPar: Int { strokes - par }
}

struct RoundStats {
    var holes: [HoleResult]

    var completed: [HoleResult] { holes.filter(\.completed) }
    var strokes: Int { completed.reduce(0) { $0 + $1.strokes } }
    var par: Int { completed.reduce(0) { $0 + $1.par } }
    var putts: Int { completed.reduce(0) { $0 + $1.putts } }
    var penalties: Int { completed.reduce(0) { $0 + $1.penalties } }

    var fairwayChances: Int { completed.filter { $0.fairwayHit != nil }.count }
    var fairwaysHit: Int { completed.filter { $0.fairwayHit == true }.count }
    var girCount: Int { completed.filter(\.gir).count }
    var scrambleChances: Int { completed.filter { !$0.gir }.count }
    var scrambles: Int { completed.filter { !$0.gir && $0.strokes <= $0.par }.count }
    /// Missed green, then got down with at most one putt and saved par or better.
    var upAndDowns: Int { completed.filter { !$0.gir && $0.putts <= 1 && $0.strokes <= $0.par }.count }

    var firPct: Double? { fairwayChances == 0 ? nil : Double(fairwaysHit) / Double(fairwayChances) }
    var girPct: Double? { completed.isEmpty ? nil : Double(girCount) / Double(completed.count) }
    var scramblePct: Double? { scrambleChances == 0 ? nil : Double(scrambles) / Double(scrambleChances) }

    static func compute(shots: [ShotData], pars: [Int]) -> RoundStats {
        let byHole = Dictionary(grouping: shots, by: \.hole)
        let holes = pars.enumerated().map { idx, par -> HoleResult in
            let hole = idx + 1
            let s = (byHole[hole] ?? []).sorted { $0.order < $1.order }
            let strokes = s.reduce(0) { $0 + 1 + $1.penalty }
            let putts = s.filter { $0.startLie == .green }.count
            let penalties = s.reduce(0) { $0 + $1.penalty }
            var fairway: Bool? = nil
            var teeMiss: Miss? = nil
            if par >= 4, let tee = s.first {
                fairway = tee.endLie == .fairway && tee.penalty == 0 && !tee.holed
                if fairway == false { teeMiss = tee.miss }
            }
            // GIR: on the green (or holed) within par − 2 strokes.
            var gir = false
            var count = 0
            for shot in s {
                count += 1 + shot.penalty
                if shot.endLie == .green || shot.holed {
                    gir = count <= par - 2
                    break
                }
            }
            return HoleResult(hole: hole, par: par, strokes: strokes, putts: putts,
                              penalties: penalties, fairwayHit: fairway, teeMiss: teeMiss,
                              gir: gir, completed: s.last?.holed == true)
        }
        return RoundStats(holes: holes)
    }

    static func compute(_ round: Round) -> RoundStats {
        compute(shots: round.shotData, pars: round.pars)
    }
}
