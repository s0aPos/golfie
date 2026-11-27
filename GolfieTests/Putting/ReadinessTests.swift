import XCTest
import CoreImage
@testable import Golfie

final class ReadinessTests: XCTestCase {
    private func firstFrame() async throws -> CVPixelBuffer {
        var gen = SyntheticStroke(); gen.fps = 60
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ready-\(UUID().uuidString).mp4")
        _ = try await gen.makeVideo(at: url)
        return try await VideoFrames.firstFrame(url: url)
    }

    private func yuv(from bgra: CVPixelBuffer) -> CVPixelBuffer {
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(bgra), CVPixelBufferGetHeight(bgra),
                            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &out)
        CIContext().render(CIImage(cvPixelBuffer: bgra), to: out!)
        return out!
    }

    func testReadyWhenEverythingVisible() async throws {
        let frame = yuv(from: try await firstFrame())          // same format the live camera delivers
        let r = ReadinessChecker.check(frame, settings: SyntheticStroke.demoSettings())
        print("READY", r)
        XCTAssertTrue(r.matFound)
        XCTAssertTrue(r.allGood, "problems: \(r.problems)")
    }

    func testNotReadyWhenAStickerIsMissing() async throws {
        let frame = yuv(from: try await firstFrame())
        var s = SyntheticStroke.demoSettings()
        s.colors[.toe] = ColorTarget(h: 290, s: 0.9, v: 0.9)    // a colour that isn't on the putter
        let r = ReadinessChecker.check(frame, settings: s)
        XCTAssertFalse(r.allGood)
        XCTAssertTrue(r.problems.contains { $0.contains("Toe") }, "problems: \(r.problems)")
    }

    func testNotReadyWithoutSetup() async throws {
        let frame = try await firstFrame()
        var s = SyntheticStroke.demoSettings(); s.colors = [:]
        XCTAssertFalse(ReadinessChecker.check(frame, settings: s).allGood)
    }
}
