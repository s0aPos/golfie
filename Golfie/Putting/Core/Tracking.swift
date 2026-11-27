import Foundation
import AVFoundation
import CoreVideo

/// One frame's worth of detections, in video pixels.
struct FrameSample: Codable {
    var t: Double
    var heel: Vec2?
    var toe: Vec2?
    var back: Vec2?
    var ball: Vec2?
}

struct TrackingResult {
    var samples: [FrameSample]
    var corners: [Vec2]
    var frameWidth: Int
    var frameHeight: Int
    var calibrationSource: String
    var fps: Double
}

enum TrackingError: LocalizedError {
    case noVideoTrack, cannotRead, noFrames
    case noCalibration
    case noColors
    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "That file has no video track."
        case .cannotRead: return "Couldn't read the video."
        case .noFrames: return "The video has no frames."
        case .noCalibration: return "The mat wasn't found. Open Setup and calibrate the mat corners."
        case .noColors: return "Sticker colours haven't been set up yet. Open Setup and tap each sticker."
        }
    }
}

/// Reads frames sequentially from a video file.
enum VideoFrames {
    static func forEach(url: URL, _ body: (CVPixelBuffer, Double, Int) -> Bool) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw TrackingError.noVideoTrack }
        guard let reader = try? AVAssetReader(asset: asset) else { throw TrackingError.cannotRead }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        out.alwaysCopiesSampleData = false
        reader.add(out)
        guard reader.startReading() else { throw TrackingError.cannotRead }
        var i = 0
        while let sb = out.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
            let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
            if !body(pb, t, i) { break }
            i += 1
        }
        reader.cancelReading()
    }

    static func firstFrame(url: URL, at seconds: Double = 0) async throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        var t0: Double?
        try await forEach(url: url) { pb, t, _ in
            if t0 == nil { t0 = t }
            if t - (t0 ?? 0) >= seconds {
                result = copyBuffer(pb)
                return false
            }
            return true
        }
        guard let r = result else { throw TrackingError.noFrames }
        return r
    }

    static func duration(url: URL) async -> Double {
        let d = try? await AVURLAsset(url: url).load(.duration).seconds
        return d ?? 0
    }

    private static func copyBuffer(_ src: CVPixelBuffer) -> CVPixelBuffer? {
        var dst: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(src), CVPixelBufferGetHeight(src), CVPixelBufferGetPixelFormatType(src), nil, &dst)
        guard let d = dst else { return nil }
        CVPixelBufferLockBaseAddress(src, .readOnly); CVPixelBufferLockBaseAddress(d, [])
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly); CVPixelBufferUnlockBaseAddress(d, []) }
        let h = CVPixelBufferGetHeight(src)
        let sbpr = CVPixelBufferGetBytesPerRow(src), dbpr = CVPixelBufferGetBytesPerRow(d)
        for y in 0..<h {
            memcpy(CVPixelBufferGetBaseAddress(d)! + y * dbpr, CVPixelBufferGetBaseAddress(src)! + y * sbpr, min(sbpr, dbpr))
        }
        return d
    }
}

/// Tracks the coloured stickers and the ball through a clip.
struct TrackingPipeline {
    var settings: AppSettings
    var progress: (Double) -> Void = { _ in }

    func run(url: URL) async throws -> TrackingResult {
        guard settings.colors[.heel] != nil || settings.colors[.toe] != nil else { throw TrackingError.noColors }
        let duration = await VideoFrames.duration(url: url)

        var samples: [FrameSample] = []
        var corners: [Vec2] = []
        var polygon: [Vec2] = []
        var calibrationSource = "saved"
        var fw = 0, fh = 0
        var failure: TrackingError?

        struct TrackState { var last: Vec2?; var vel = Vec2.zero; var misses = 0 }
        var states: [MarkerRole: TrackState] = [:]
        let roles: [MarkerRole] = [.heel, .toe, .back, .ball]
        var t0: Double?
        var lastT: Double?
        var dts: [Double] = []

        try await VideoFrames.forEach(url: url) { pb, t, index in
            withPixels(pb) { v in
                if index == 0 {
                    fw = v.width; fh = v.height
                    var found: [Vec2]?
                    if settings.autoDetectMat {
                        found = MatDetector.detect(in: v, expectedAspect: settings.matLengthMM / settings.matWidthMM)
                        if found != nil { calibrationSource = "auto-detected" }
                    }
                    if found == nil, let saved = settings.calibration {
                        found = ReadinessChecker.scaled(saved, toWidth: v.width, height: v.height)
                        calibrationSource = "saved"
                    }
                    guard let c = found else { failure = .noCalibration; return }
                    corners = c
                    polygon = expandPolygon(c, by: 1.12)
                    t0 = t
                }
                if failure != nil { return }
                let s = Double(v.width) / 1920.0
                var sample = FrameSample(t: t - (t0 ?? t))
                for role in roles {
                    guard let color = settings.colors[role] else { continue }
                    var st = states[role] ?? TrackState()
                    let isBall = role == .ball
                    let predicted = st.last.map { $0 + st.vel }
                    var q = BlobQuery(target: color,
                                      minArea: max(3, Int((isBall ? 120 : 10) * s * s)),
                                      maxArea: Int((isBall ? 24000 : 5000) * s * s),
                                      requireRound: isBall)
                    q.polygon = polygon
                    var blob: Blob?
                    if let p = predicted, st.misses < 4 {
                        let r = max((isBall ? 70 : 60) * s, 3 * st.vel.length + 40 * s) * Double(1 + st.misses)
                        q.roi = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                        q.near = p
                        blob = BlobFinder.find(in: v, q)
                    } else if st.last == nil || index % 10 == 0 {
                        q.near = st.last
                        blob = BlobFinder.find(in: v, q)
                    }
                    if let b = blob {
                        if let last = st.last { st.vel = (b.centroid - last) * 0.7 + st.vel * 0.3 }
                        st.last = b.centroid
                        st.misses = 0
                        switch role {
                        case .heel: sample.heel = b.centroid
                        case .toe: sample.toe = b.centroid
                        case .back: sample.back = b.centroid
                        case .ball: sample.ball = b.centroid
                        }
                    } else {
                        st.misses += 1
                        if st.misses > 3 { st.vel = .zero }
                    }
                    states[role] = st
                }
                samples.append(sample)
                if let l = lastT { dts.append(t - l) }
                lastT = t
            }
            if failure != nil { return false }
            if index % 8 == 0, duration > 0 { progress(min(1, (t - (t0 ?? t)) / duration)) }
            return true
        }
        if let f = failure { throw f }
        guard samples.count > 10 else { throw TrackingError.noFrames }
        let fps = 1 / max(1e-6, (dts.reduce(0, +)) / Double(max(1, dts.count)))
        progress(1)
        return TrackingResult(samples: samples, corners: corners, frameWidth: fw, frameHeight: fh,
                              calibrationSource: calibrationSource, fps: fps)
    }
}
