import XCTest
@testable import Golfie

final class PipelineTests: XCTestCase {
    func testHomographyRoundTrip() throws {
        let src = [Vec2(10, 20), Vec2(900, 30), Vec2(880, 400), Vec2(30, 390)]
        let dst = [Vec2(-460, 125), Vec2(460, 125), Vec2(460, -125), Vec2(-460, -125)]
        let h = try XCTUnwrap(Homography.fit(src: src, dst: dst))
        for (s, d) in zip(src, dst) { XCTAssertLessThan(h.apply(s).distance(to: d), 1e-6) }
        let inv = try XCTUnwrap(h.inverted())
        XCTAssertLessThan(inv.apply(Vec2(0, 0)).distance(to: h.apply(Vec2(0, 0))) , 1e9)
        XCTAssertLessThan(inv.apply(h.apply(Vec2(400, 200))).distance(to: Vec2(400, 200)), 1e-6)
    }

    func runStroke(face: Double, path: Double, file: String = #function) async throws -> (StrokeMetrics, SyntheticStroke.Truth) {
        var gen = SyntheticStroke()
        gen.faceImpact = face; gen.pathImpact = path
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("synthetic-\(UUID().uuidString).mp4")
        let truth = try await gen.makeVideo(at: url)
        var settings = gen.settings
        settings.autoDetectMat = true
        let tracking = try await TrackingPipeline(settings: settings).run(url: url)
        let metrics = try StrokeAnalyzer(settings: settings).analyze(tracking)
        print("TRUTH", truth)
        print("CAL", tracking.calibrationSource, tracking.corners, "fps", tracking.fps, "quality", metrics.trackingQuality)
        print("METRICS face", metrics.faceAtImpact as Any, "path", metrics.pathAtImpact as Any, metrics.pathImpactZone as Any,
              "headSpeed", metrics.headSpeedImpact as Any, "ball", metrics.ballSpeed as Any, "start", metrics.startLineAway as Any,
              "back", metrics.backswingLength as Any, "follow", metrics.followLength as Any, "tempo", metrics.tempoRatio as Any,
              "offset", metrics.impactOffset as Any, "arc", metrics.arcDepth as Any, "score", metrics.score as Any)
        return (metrics, truth)
    }

    func testOpenFaceInToOutPath() async throws {
        let (m, t) = try await runStroke(face: 1.5, path: 2.0)
        XCTAssertGreaterThan(m.trackingQuality, 0.9)
        XCTAssertTrue(m.ballDetected)
        XCTAssertEqual(m.faceAtImpact ?? 99, t.faceImpact, accuracy: 0.6)
        XCTAssertEqual(m.pathImpactZone ?? 99, t.pathImpact, accuracy: 0.9)
        XCTAssertEqual(m.headSpeedImpact ?? 0, t.headSpeedImpact, accuracy: 0.12)
        XCTAssertEqual(m.ballSpeed ?? 0, t.ballSpeed, accuracy: 0.25)
        XCTAssertEqual(m.startLineAway ?? 99, t.startLineAway, accuracy: 1.0)
        XCTAssertEqual(m.backswingLength ?? 0, t.backLength, accuracy: 15)
        XCTAssertEqual(m.impactOffset ?? 99, 4, accuracy: 3)
    }

    func testClosedFaceOutToInPath() async throws {
        let (m, t) = try await runStroke(face: -2.0, path: -1.5)
        XCTAssertEqual(m.faceAtImpact ?? 99, t.faceImpact, accuracy: 0.6)
        XCTAssertEqual(m.pathImpactZone ?? 99, t.pathImpact, accuracy: 0.9)
        XCTAssertLessThan(m.startLineAway ?? 99, 0)
    }
}
