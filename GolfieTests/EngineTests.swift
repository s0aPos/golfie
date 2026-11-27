import XCTest
@testable import Golfie

final class EngineTests: XCTestCase {
    func testInterpolationBetweenPoints() {
        // Fairway 100 → 2.80, 120 → 2.85, so 110 → 2.825
        XCTAssertEqual(ExpectedStrokes.tour(.fairway, 110), 2.825, accuracy: 0.0001)
        XCTAssertEqual(ExpectedStrokes.tour(.green, 10), 1.61, accuracy: 0.0001)
        XCTAssertEqual(ExpectedStrokes.tour(.green, 0), 0)
    }

    func testHandicapBaselineIsHigherThanTour() {
        let tour = ExpectedStrokes.value(.fairway, 150, handicap: 0)
        let h15 = ExpectedStrokes.value(.fairway, 150, handicap: 15)
        XCTAssertGreaterThan(h15, tour)
        XCTAssertEqual(ExpectedStrokes.value(.green, 0, handicap: 15), 0)
    }

    private func par4Birdie() -> [ShotData] {
        [
            ShotData(hole: 1, order: 1, par: 4, club: "Driver", startLie: .tee, startDist: 400, endLie: .fairway, endDist: 140),
            ShotData(hole: 1, order: 2, par: 4, club: "9 Iron", startLie: .fairway, startDist: 140, endLie: .green, endDist: 12),
            ShotData(hole: 1, order: 3, par: 4, club: "Putter", startLie: .green, startDist: 12, endLie: .green, endDist: 0, holed: true),
        ]
    }

    func testHoleSGSumsToBaselineMinusScore() {
        // Telescoping: sum of shot SG = E(tee) − strokes.
        let shots = par4Birdie()
        for hcp in [0.0, 10.0] {
            let sg = StrokesGained.evaluate(shots, handicap: hcp)
            let expected = ExpectedStrokes.value(.tee, 400, handicap: hcp) - 3
            XCTAssertEqual(sg.total, expected, accuracy: 1e-9)
        }
    }

    func testPenaltyCountsAgainstShot() {
        var s = ShotData(hole: 1, order: 1, par: 4, club: "Driver", startLie: .tee, startDist: 400, endLie: .rough, endDist: 160)
        let clean = StrokesGained.value(s, handicap: 0)
        s.penalty = 1
        XCTAssertEqual(StrokesGained.value(s, handicap: 0), clean - 1, accuracy: 1e-9)
    }

    func testCategorization() {
        let shots = par4Birdie()
        XCTAssertEqual(StrokesGained.category(shots[0]), .offTheTee)
        XCTAssertEqual(StrokesGained.category(shots[1]), .approach)
        XCTAssertEqual(StrokesGained.category(shots[2]), .putting)
        let par3Tee = ShotData(hole: 2, order: 1, par: 3, club: "7 Iron", startLie: .tee, startDist: 165, endLie: .green, endDist: 20)
        XCTAssertEqual(StrokesGained.category(par3Tee), .approach)
        let chip = ShotData(hole: 2, order: 2, par: 3, club: "LW", startLie: .rough, startDist: 15, endLie: .green, endDist: 4)
        XCTAssertEqual(StrokesGained.category(chip), .aroundGreen)
    }

    func testRoundStats() {
        var shots = par4Birdie()
        // Hole 2 par 3: miss green, chip, one putt (scramble / up & down)
        shots += [
            ShotData(hole: 2, order: 1, par: 3, club: "7 Iron", startLie: .tee, startDist: 165, endLie: .rough, endDist: 15),
            ShotData(hole: 2, order: 2, par: 3, club: "LW", startLie: .rough, startDist: 15, endLie: .green, endDist: 4),
            ShotData(hole: 2, order: 3, par: 3, club: "Putter", startLie: .green, startDist: 4, endLie: .green, endDist: 0, holed: true),
        ]
        let stats = RoundStats.compute(shots: shots, pars: [4, 3])
        XCTAssertEqual(stats.strokes, 6)
        XCTAssertEqual(stats.par, 7)
        XCTAssertEqual(stats.fairwaysHit, 1)
        XCTAssertEqual(stats.fairwayChances, 1)
        XCTAssertEqual(stats.girCount, 1)
        XCTAssertEqual(stats.scrambles, 1)
        XCTAssertEqual(stats.upAndDowns, 1)
        XCTAssertEqual(stats.putts, 2)
    }

    func testBiggestLeak() {
        let sg = StrokesGained.evaluate(par4Birdie(), handicap: 0)
        let leak = Insights.biggestLeak([sg])
        XCTAssertNotNil(leak)
    }
}
