import XCTest
import AVFoundation
@testable import Golfie

final class CaptureTests: XCTestCase {
    func testAutoCaptureCutsOneStrokeFromContinuousFeed() async throws {
        var gen = SyntheticStroke()
        gen.faceImpact = 1.2; gen.pathImpact = 1.0
        let src = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString).mp4")
        let truth = try await gen.makeVideo(at: src)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clips-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let q = DispatchQueue(label: "test.capture")
        let cap = StrokeCapturer(queue: q, directory: dir)
        let lock = NSLock()
        var clips: [(URL, Bool)] = []
        cap.onClip = { u, a in lock.lock(); clips.append((u, a)); lock.unlock() }
        cap.setAuto(true)

        func feed(_ pb: CVPixelBuffer, _ t: Double) {
            q.sync { cap.ingest(pb, CMTime(seconds: t, preferredTimescale: 240_000)) }
            Thread.sleep(forTimeInterval: 0.0015)
        }
        var first: CVPixelBuffer?
        var last: CVPixelBuffer?
        var lastT = 0.0
        try await VideoFrames.forEach(url: src) { pb, t, i in
            if i == 0 {
                first = pb
                for k in 0..<240 { feed(pb, Double(k) / 240) }      // 1 s of a still scene first
            }
            feed(pb, 1.0 + t); last = pb; lastT = 1.0 + t
            return true
        }
        if let last { for k in 1...360 { feed(last, lastT + Double(k) / 240) } }   // still again afterwards
        _ = first

        for _ in 0..<100 { lock.lock(); let n = clips.count; lock.unlock(); if n > 0 { break }; try await Task.sleep(nanoseconds: 100_000_000) }
        lock.lock(); let got = clips; lock.unlock()
        XCTAssertEqual(got.count, 1, "expected exactly one auto-captured stroke")
        guard let clip = got.first else { return }
        XCTAssertTrue(clip.1)
        let dur = await VideoFrames.duration(url: clip.0)
        print("CLIP duration", dur)
        XCTAssertLessThan(dur, 5.5)

        var ts: [Double] = []
        try await VideoFrames.forEach(url: clip.0) { _, t, _ in ts.append(t); return true }
        let dts = zip(ts.dropFirst(), ts).map { $0 - $1 }
        print("CLIP frames", ts.count, "first", ts.first ?? 0, "dt min", dts.min() ?? 0, "max", dts.max() ?? 0, "gaps>8ms", dts.filter { $0 > 0.008 }.count)
        let settings = gen.settings
        let tracking = try await TrackingPipeline(settings: settings).run(url: clip.0)
        let m = try StrokeAnalyzer(settings: settings).analyze(tracking)
        print("CLIP METRICS face", m.faceAtImpact as Any, "path", m.pathImpactZone as Any, "speed", m.headSpeedImpact as Any)
        XCTAssertTrue(m.ballDetected)
        XCTAssertEqual(m.faceAtImpact ?? 99, truth.faceImpact, accuracy: 0.8)
        XCTAssertEqual(m.headSpeedImpact ?? 0, truth.headSpeedImpact, accuracy: 0.15)
    }
}
