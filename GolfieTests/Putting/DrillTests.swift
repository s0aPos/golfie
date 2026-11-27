import XCTest
@testable import Golfie

final class DrillTests: XCTestCase {
    func testSquareFacePassAndFail() {
        let d = DrillCatalog.drill(id: "square-face")!
        var m = StrokeMetrics(); m.ballDetected = true
        m.faceAtImpact = 0.4; m.startLineAway = 0.8
        XCTAssertTrue(d.evaluate(m, attempt: 0).allSatisfy(\.passed))
        m.faceAtImpact = 1.6
        XCTAssertFalse(d.evaluate(m, attempt: 0).allSatisfy(\.passed))
    }

    func testBallCriteriaFailWithoutBall() {
        let d = DrillCatalog.drill(id: "centre-strike")!
        var m = StrokeMetrics(); m.impactOffset = 1; m.ballDetected = false
        XCTAssertFalse(d.evaluate(m, attempt: 0).allSatisfy(\.passed))
    }

    func testTempoBeatsUseMetronome() {
        let d = DrillCatalog.drill(id: "tempo-2-1")!
        var m = StrokeMetrics()
        m.metronomeBPM = 80          // 750 ms beat
        m.backswingTime = 1.5; m.forwardTime = 0.75; m.tempoRatio = 2.0
        XCTAssertTrue(d.evaluate(m, attempt: 0).allSatisfy(\.passed))
        m.metronomeBPM = nil
        XCTAssertFalse(d.evaluate(m, attempt: 0).allSatisfy(\.passed))
    }

    func testLadderRotatesSteps() {
        let d = DrillCatalog.drill(id: "distance-ladder")!
        XCTAssertNotEqual(d.step(forAttempt: 0).title, d.step(forAttempt: 1).title)
        XCTAssertEqual(d.step(forAttempt: 0).title, d.step(forAttempt: 3).title)
        XCTAssertGreaterThanOrEqual(DrillCatalog.all.count, 25)
    }
}
