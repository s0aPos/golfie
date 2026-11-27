import Foundation
import SwiftData

/// What the golfer controls about a shot. Where it *started* is never stored here:
/// it is derived from the previous shot's result (or the tee), so edits can't break the chain.
struct ShotResult: Identifiable, Equatable {
    var id = UUID()
    var club: String
    var endLie: Lie
    var endDist: Double        // feet on the green, yards elsewhere; ignored when holed
    var penalty: Int = 0
    var miss: Miss = .none
    var holed: Bool = false

    static func == (a: ShotResult, b: ShotResult) -> Bool {
        a.club == b.club && a.endLie == b.endLie && a.endDist == b.endDist &&
        a.penalty == b.penalty && a.miss == b.miss && a.holed == b.holed
    }
}

/// An editable copy of a round. Nothing touches the database until `commit`.
struct RoundDraft: Equatable {
    var date: Date
    var courseName: String
    var notes: String
    var finished: Bool
    var pars: [Int]
    var yards: [Int]
    var holes: [[ShotResult]]          // index 0 = hole 1

    init(_ round: Round) {
        date = round.date
        courseName = round.courseName
        notes = round.notes
        finished = round.finished
        pars = round.pars
        yards = round.yards
        holes = (1...max(1, round.holeCount)).map { h in
            round.shots(onHole: h).map {
                ShotResult(club: $0.club, endLie: $0.endLie, endDist: $0.endDist,
                           penalty: $0.penalty, miss: $0.miss, holed: $0.holed)
            }
        }
    }

    /// Full shot data for one hole, with every start taken from the shot before it.
    func shotData(hole h: Int) -> [ShotData] {
        RoundDraft.rechain(holes[h - 1], hole: h, par: pars[h - 1], teeYards: Double(yards[h - 1]))
    }

    var allShotData: [ShotData] { (1...holes.count).flatMap { shotData(hole: $0) } }

    static func rechain(_ results: [ShotResult], hole: Int, par: Int, teeYards: Double) -> [ShotData] {
        var startLie: Lie = .tee
        var startDist = teeYards
        return results.enumerated().map { i, r in
            let d = ShotData(hole: hole, order: i + 1, par: par, club: r.club,
                             startLie: startLie, startDist: startDist,
                             endLie: r.holed ? .green : r.endLie, endDist: r.holed ? 0 : r.endDist,
                             penalty: r.penalty, miss: r.miss, holed: r.holed)
            startLie = d.endLie
            startDist = d.endDist
            return d
        }
    }

    // MARK: Editing helpers (keep "holed" only on the last shot)

    mutating func setHoled(_ on: Bool, hole h: Int, index i: Int) {
        holes[h - 1][i].holed = on
        if on { holes[h - 1].removeSubrange((i + 1)...) }    // nothing can come after the ball is in
    }

    mutating func insertShot(hole h: Int, at i: Int) {
        var shots = holes[h - 1]
        let prevClub = i > 0 ? shots[i - 1].club : (pars[h - 1] == 3 ? "7 Iron" : "Driver")
        let fromGreen = i > 0 && (shots[i - 1].endLie == .green)
        shots.insert(ShotResult(club: fromGreen ? "Putter" : prevClub, endLie: .green, endDist: fromGreen ? 3 : 20), at: i)
        holes[h - 1] = shots
    }

    mutating func deleteShot(hole h: Int, at i: Int) {
        holes[h - 1].remove(at: i)
    }

    /// Problems worth flagging on a hole. Saving is still allowed.
    func issues(hole h: Int) -> [String] {
        let shots = holes[h - 1]
        var out: [String] = []
        if shots.isEmpty { return ["No shots logged"] }
        for (i, s) in shots.enumerated() where !s.holed && s.endDist <= 0 {
            out.append("Shot \(i + 1) needs a distance left")
        }
        if shots.last?.holed != true { out.append("Not holed out, so this hole won't count in stats") }
        return out
    }

    // MARK: Save

    @MainActor func commit(to round: Round, in ctx: ModelContext) throws {
        round.date = date
        round.courseName = courseName.trimmingCharacters(in: .whitespaces).isEmpty ? round.courseName : courseName
        round.notes = notes
        round.finished = finished
        round.pars = pars
        round.yards = yards
        for s in round.shots { ctx.delete(s) }
        for d in allShotData {
            let shot = Shot(hole: d.hole, order: d.order, par: d.par, club: d.club,
                            startLie: d.startLie, startDist: d.startDist, endLie: d.endLie, endDist: d.endDist,
                            penalty: d.penalty, miss: d.miss, holed: d.holed)
            ctx.insert(shot)
            shot.round = round
        }
        try ctx.save()
    }
}
