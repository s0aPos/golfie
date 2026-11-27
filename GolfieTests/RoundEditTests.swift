import XCTest
import SwiftData
@testable import Golfie

@MainActor
final class RoundEditTests: XCTestCase {
    private var container: ModelContainer!
    private var ctx: ModelContext { container.mainContext }

    override func setUp() async throws {
        let schema = Schema([Course.self, Round.self, Shot.self, Club.self, SimSession.self, SimShot.self])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    /// Hole 1: par 4, 400 yd. Driver → fairway 150, 8 iron → green 20 ft, two putts. Hole 2: par 3 hole-in-one.
    private func makeRound() throws -> Round {
        let r = Round(courseName: "Pines", pars: [4, 3], yards: [400, 150])
        r.finished = true
        ctx.insert(r)
        let shots = [
            Shot(hole: 1, order: 1, par: 4, club: "Driver", startLie: .tee, startDist: 400, endLie: .fairway, endDist: 150),
            Shot(hole: 1, order: 2, par: 4, club: "8 Iron", startLie: .fairway, startDist: 150, endLie: .green, endDist: 20),
            Shot(hole: 1, order: 3, par: 4, club: "Putter", startLie: .green, startDist: 20, endLie: .green, endDist: 2),
            Shot(hole: 1, order: 4, par: 4, club: "Putter", startLie: .green, startDist: 2, endLie: .green, endDist: 0, holed: true),
            Shot(hole: 2, order: 1, par: 3, club: "8 Iron", startLie: .tee, startDist: 150, endLie: .green, endDist: 0, holed: true),
        ]
        for s in shots { ctx.insert(s); s.round = r }
        try ctx.save()
        return r
    }

    func testDraftMatchesRoundUntilEdited() throws {
        let r = try makeRound()
        let d = RoundDraft(r)
        XCTAssertEqual(d, RoundDraft(r))
        XCTAssertEqual(d.allShotData, r.shotData, "re-chaining an untouched round reproduces it exactly")
    }

    func testChangingADistanceMovesTheNextShotsStart() throws {
        var d = RoundDraft(try makeRound())
        d.holes[0][0].endDist = 120               // drive went further
        let h = d.shotData(hole: 1)
        XCTAssertEqual(h[1].startDist, 120)
        XCTAssertEqual(h[1].startLie, .fairway)
        d.holes[0][1].endLie = .sand              // approach found a bunker
        d.holes[0][1].endDist = 12
        XCTAssertEqual(d.shotData(hole: 1)[2].startLie, .sand)
        XCTAssertEqual(d.shotData(hole: 1)[2].startDist, 12)
    }

    func testEditingYardageMovesTheTeeShot() throws {
        var d = RoundDraft(try makeRound())
        d.yards[0] = 430
        XCTAssertEqual(d.shotData(hole: 1)[0].startDist, 430)
    }

    func testDeleteAndInsertRechain() throws {
        var d = RoundDraft(try makeRound())
        d.deleteShot(hole: 1, at: 2)              // forgot you made the 20-footer: remove the first putt
        var h = d.shotData(hole: 1)
        XCTAssertEqual(h.count, 3)
        XCTAssertEqual(h[2].startDist, 20, "the last putt now starts where the approach finished")
        XCTAssertEqual(h.map(\.order), [1, 2, 3])

        d.insertShot(hole: 1, at: 1)              // a forgotten punch-out
        h = d.shotData(hole: 1)
        XCTAssertEqual(h.count, 4)
        XCTAssertEqual(h[1].startDist, 150)
        XCTAssertEqual(h[2].startLie, h[1].endLie)
        XCTAssertEqual(h.map(\.order), [1, 2, 3, 4])
    }

    func testHoledOnlyOnLastShot() throws {
        var d = RoundDraft(try makeRound())
        d.setHoled(true, hole: 1, index: 1)       // the approach went in: eagle
        let h = d.shotData(hole: 1)
        XCTAssertEqual(h.count, 2)
        XCTAssertTrue(h[1].holed)
        XCTAssertEqual(h[1].endDist, 0)
        XCTAssertEqual(RoundStats.compute(shots: d.allShotData, pars: d.pars).holes[0].strokes, 2)
    }

    func testIssues() throws {
        var d = RoundDraft(try makeRound())
        XCTAssertTrue(d.issues(hole: 1).isEmpty)
        d.setHoled(false, hole: 1, index: 3)
        XCTAssertTrue(d.issues(hole: 1).contains { $0.contains("Not holed out") })
        d.holes[0][0].endDist = 0
        XCTAssertTrue(d.issues(hole: 1).contains { $0.contains("Shot 1 needs a distance") })
    }

    func testCommitWritesShotsAndDetails() throws {
        let r = try makeRound()
        let before = StrokesGained.evaluate(r, handicap: 0).total
        var d = RoundDraft(r)
        d.courseName = "Pines GC"
        d.notes = "Windy"
        d.deleteShot(hole: 1, at: 2)              // one-putt instead of two
        d.holes[0][2].penalty = 0
        try d.commit(to: r, in: ctx)

        let rounds = try ctx.fetch(FetchDescriptor<Round>())
        XCTAssertEqual(rounds.count, 1)
        XCTAssertEqual(r.courseName, "Pines GC")
        XCTAssertEqual(r.notes, "Windy")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Shot>()), 4, "old shots replaced, none left orphaned")
        XCTAssertEqual(r.shots(onHole: 1).count, 3)
        XCTAssertEqual(r.shots(onHole: 1)[2].startDist, 20)
        XCTAssertEqual(RoundStats.compute(r).strokes, 4)
        XCTAssertEqual(StrokesGained.evaluate(r, handicap: 0).total, before + 1, accuracy: 1e-9,
                       "one fewer stroke = exactly one more stroke gained")
        XCTAssertEqual(RoundDraft(r), d, "re-reading the saved round gives back the draft")
    }

    func testBlankCourseNameKeepsOriginal() throws {
        let r = try makeRound()
        var d = RoundDraft(r)
        d.courseName = "   "
        try d.commit(to: r, in: ctx)
        XCTAssertEqual(r.courseName, "Pines")
    }
}
