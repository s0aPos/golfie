import XCTest
import CoreGraphics
@testable import Golfie

final class PoseEngineTests: XCTestCase {
    func testCleanSwingIsDetectedWithTempo() throws {
        let s = DemoSwing()
        let swings = SwingDetector.swings(in: s.frames())
        XCTAssertEqual(swings.count, 1)
        let m = try XCTUnwrap(swings.first)
        XCTAssertEqual(m.top, 1.9, accuracy: 0.08)
        XCTAssertEqual(m.impact, 2.2 - 0.08 * 0.3, accuracy: 0.06)
        XCTAssertEqual(try XCTUnwrap(m[.tempoRatio]), 3.0, accuracy: 0.45)
        XCTAssertLessThan(try XCTUnwrap(m[.headSway]), 3)
        XCTAssertGreaterThan(try XCTUnwrap(m[.finishBalance]), 95)
        XCTAssertEqual(try XCTUnwrap(m[.leadWeightShift]), 30, accuracy: 3)
    }

    func testHeadSwayAndHipSlideAreMeasured() throws {
        var s = DemoSwing(); s.headSwayAtImpact = 0.25; s.hipSlideAtTop = 0.3
        let m = try XCTUnwrap(SwingDetector.swings(in: s.frames()).first)
        XCTAssertEqual(try XCTUnwrap(m[.headSway]), 25, accuracy: 3)
        XCTAssertEqual(try XCTUnwrap(m[.hipSlide]), 30, accuracy: 3)
    }

    func testWobblyFinishScoresLowerBalance() throws {
        var s = DemoSwing(); s.finishWobble = 0.06
        let m = try XCTUnwrap(SwingDetector.swings(in: s.frames()).first)
        let still = try XCTUnwrap(SwingDetector.swings(in: DemoSwing().frames()).first)
        XCTAssertLessThan(try XCTUnwrap(m[.finishBalance]), 80)
        XCTAssertGreaterThan(try XCTUnwrap(still[.finishBalance]), try XCTUnwrap(m[.finishBalance]))
    }

    func testRushedTempo() throws {
        var s = DemoSwing(); s.backswing = 0.45; s.downswing = 0.3
        let m = try XCTUnwrap(SwingDetector.swings(in: s.frames()).first)
        XCTAssertEqual(try XCTUnwrap(m[.tempoRatio]), 1.5, accuracy: 0.35)
    }

    func testDownTheLineMetrics() throws {
        var s = DemoSwing(); s.downTheLine = true; s.earlyExtension = 0.12; s.spineLoss = 10
        let m = try XCTUnwrap(SwingDetector.swings(in: s.frames()).first)
        XCTAssertEqual(try XCTUnwrap(m[.earlyExtension]), 12, accuracy: 2)
        XCTAssertEqual(try XCTUnwrap(m[.spineAngleChange]), 10, accuracy: 2.5)

        var r = DemoSwing(); r.downTheLine = true; r.headRise = 0.08
        let rm = try XCTUnwrap(SwingDetector.swings(in: r.frames()).first)
        XCTAssertEqual(try XCTUnwrap(rm[.headHeightChange]), 8, accuracy: 2)

        let clean = try XCTUnwrap(SwingDetector.swings(in: { var c = DemoSwing(); c.downTheLine = true; return c }().frames()).first)
        XCTAssertLessThan(abs(try XCTUnwrap(clean[.earlyExtension])), 1.5)
    }

    func testHalfSwingCountsButWaggleDoesNot() {
        var half = DemoSwing(); half.topHeight = 0.35
        XCTAssertEqual(SwingDetector.swings(in: half.frames()).count, 1, "nine-to-three swings must count")
        var waggle = DemoSwing(); waggle.topHeight = 0.15
        XCTAssertEqual(SwingDetector.swings(in: waggle.frames()).count, 0)
    }

    func testCountsSeveralSwingsInOneStream() {
        var frames: [PoseFrame] = []
        var t = 0.0
        for i in 0..<5 {
            var s = DemoSwing(); s.headSwayAtImpact = Double(i) * 0.05
            let f = s.frames(startingAt: t)
            frames += f
            t = (f.last?.t ?? t) + 1 / 30
        }
        let swings = SwingDetector.swings(in: frames)
        XCTAssertEqual(swings.count, 5)
        XCTAssertLessThan(swings[0][.headSway] ?? 99, swings[4][.headSway] ?? 0)
    }

    func testMissingFramesAndWalkingAwayDoNotCrashOrCount() {
        var frames = DemoSwing().frames()
        for i in stride(from: 0, to: frames.count, by: 4) { frames[i].joints[.leftWrist] = nil; frames[i].joints[.rightWrist] = nil }
        XCTAssertEqual(SwingDetector.swings(in: frames).count, 1, "dropped wrist detections are tolerated")
        XCTAssertEqual(SwingDetector.swings(in: []).count, 0)
    }

    func testRepEvaluationAgainstChecks() throws {
        var s = DemoSwing(); s.headSwayAtImpact = 0.3
        let m = try XCTUnwrap(SwingDetector.swings(in: s.frames()).first)
        let checks = [PoseCheck(metric: .headSway, max: 20), PoseCheck(metric: .finishBalance, min: 70)]
        let r = RepResult.evaluate(m, number: 1, checks: checks, autoScore: true)
        XCTAssertEqual(r.passed, false)
        XCTAssertEqual(r.failedChecks, [.headSway])
        XCTAssertNil(RepResult.evaluate(m, number: 1, checks: checks, autoScore: false).passed, "review drills don't auto-score")

        let good = try XCTUnwrap(SwingDetector.swings(in: DemoSwing().frames()).first)
        XCTAssertEqual(RepResult.evaluate(good, number: 2, checks: checks, autoScore: true).passed, true)
    }

    /// Every pose drill's thresholds are passable by a clean swing and failed by an exaggerated fault.
    func testLibraryPoseDrillsSeparateGoodFromBad() throws {
        for d in DrillStore.shared.drills {
            guard let cam = d.camera, cam.mode == .pose, let checks = cam.checks else { continue }
            var good = DemoSwing(); good.downTheLine = cam.view == .downTheLine; good.weightShiftAtFinish = 0.4
            let gm = try XCTUnwrap(SwingDetector.swings(in: good.frames()).first, d.id)
            XCTAssertEqual(RepResult.evaluate(gm, number: 1, checks: checks, autoScore: true).passed, true,
                           "\(d.id): clean swing should pass \(checks.map(\.target))")
            var bad = good
            bad.headSwayAtImpact = 0.5; bad.hipSlideAtTop = 0.5; bad.finishWobble = 0.1; bad.weightShiftAtFinish = 0
            bad.earlyExtension = 0.2; bad.spineLoss = 15; bad.backswing = 0.4
            let bm = try XCTUnwrap(SwingDetector.swings(in: bad.frames()).first, d.id)
            XCTAssertEqual(RepResult.evaluate(bm, number: 1, checks: checks, autoScore: true).passed, false, "\(d.id): faulty swing should fail")
        }
    }
}
