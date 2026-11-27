import Foundation
import AVFoundation
import CoreVideo

/// Always-on stroke capture. Feed it every camera frame.
///
/// While idle it keeps a short rolling pre-roll of frames and watches for motion. When the putter starts moving it
/// starts an (already prepared) video writer, writes the pre-roll and then the live frames, and stops once things go
/// quiet again. The finished clip contains just that stroke. Manual start/stop uses the same writer.
///
/// All methods must be called on `queue`; `ingest` is called from the camera delegate on that queue.
final class StrokeCapturer {
    struct Config {
        var preRoll = 0.6            // seconds of frames kept before the trigger
        var quietEnd = 0.8           // seconds without motion that end a stroke
        var maxLength = 7.0
        var cooldown = 0.6
        var motionPixels = 12.0      // changed sample points needed to count as motion
        var minMotionFrames = 3
    }

    var config = Config()
    let queue: DispatchQueue
    let directory: URL
    /// A finished clip. `true` if it was triggered automatically.
    var onClip: ((URL, Bool) -> Void)?
    var onRecordingChanged: ((Bool) -> Void)?
    /// Called every `probeInterval` s while idle with a private copy of the latest frame (for the readiness check). Call `probeFinished()` when done.
    var onProbe: ((CVPixelBuffer) -> Void)?
    var probeInterval = 0.4
    private var probeEnabled = false
    private var probeBusy = false
    private var lastProbeT = -10.0

    private enum Mode { case idle, auto, manual }
    private var mode = Mode.idle
    private var autoEnabled = false
    private var manualRequested = false

    private var ring: [(CVPixelBuffer, CMTime)] = []
    private var pool: CVPixelBufferPool?
    private var poolKey = ""

    private var prevGrid: [UInt8] = []
    private var baseline = 0.0
    private var streak = 0
    private var fps = 60.0
    private var lastT: Double?
    private var cooldownUntil = -1.0
    private var lastMotionT = 0.0
    private var startT = 0.0

    private struct Prepared { var writer: AVAssetWriter; var input: AVAssetWriterInput; var adaptor: AVAssetWriterInputPixelBufferAdaptor; var url: URL; var key: String }
    private var prepared: Prepared?
    private var arming = false
    private var active: Prepared?
    private var stopCompletion: ((URL?) -> Void)?
    /// Frames waiting for the encoder. Pre-roll goes in as a burst, so nothing is dropped when the encoder is momentarily busy.
    private var pending: [(CVPixelBuffer, CMTime)] = []

    init(queue: DispatchQueue, directory: URL) {
        self.queue = queue; self.directory = directory
    }

    // MARK: Control (thread-safe)

    func setAuto(_ on: Bool) {
        queue.async {
            self.autoEnabled = on
            if !on {
                self.ring.removeAll(); self.streak = 0
                if let p = self.prepared { p.writer.cancelWriting(); self.prepared = nil }
            }
        }
    }

    func setProbe(_ on: Bool) { queue.async { self.probeEnabled = on } }
    func probeFinished() { queue.async { self.probeBusy = false } }

    func startManual() { queue.async { if self.mode == .idle { self.manualRequested = true } } }

    func stopManual(_ completion: @escaping (URL?) -> Void) {
        queue.async {
            if self.manualRequested { self.manualRequested = false; completion(nil); return }
            guard self.mode != .idle else { completion(nil); return }
            self.stopCompletion = completion
            self.finish()
        }
    }

    // MARK: Frames

    func ingest(_ pb: CVPixelBuffer, _ pts: CMTime) {
        let t = pts.seconds
        if let l = lastT, t > l { fps = fps * 0.97 + (1 / (t - l)) * 0.03 }
        lastT = t
        let moving = updateMotion(pb)

        switch mode {
        case .idle:
            if manualRequested { manualRequested = false; begin(.manual, pb, pts); return }
            if probeEnabled, !probeBusy, t - lastProbeT >= probeInterval, let copy = copyBuffer(pb) {
                probeBusy = true; lastProbeT = t
                onProbe?(copy)
            }
            guard autoEnabled else { return }
            armIfNeeded(pb)
            if t < cooldownUntil { ring.removeAll(); streak = 0; return }
            streak = moving ? streak + 1 : 0
            if streak >= config.minMotionFrames { begin(.auto, pb, pts); return }
            pushRing(pb, pts)
        case .auto, .manual:
            drain()
            append(pb, pts)
            if moving { lastMotionT = t }
            if mode == .auto, t - lastMotionT > config.quietEnd || t - startT > config.maxLength { finish() }
            else if mode == .manual, t - startT > 60 { finish() }
        }
    }

    // MARK: Motion

    /// Compares a coarse luma grid with the previous frame, ignoring global brightness change.
    private func updateMotion(_ pb: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let planar = CVPixelBufferIsPlanar(pb)
        let base: UnsafeMutableRawPointer?
        let stride: Int, w: Int, h: Int, bpp: Int, off: Int
        if planar {
            base = CVPixelBufferGetBaseAddressOfPlane(pb, 0)
            stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
            w = CVPixelBufferGetWidthOfPlane(pb, 0); h = CVPixelBufferGetHeightOfPlane(pb, 0); bpp = 1; off = 0
        } else {
            base = CVPixelBufferGetBaseAddress(pb)
            stride = CVPixelBufferGetBytesPerRow(pb); w = CVPixelBufferGetWidth(pb); h = CVPixelBufferGetHeight(pb); bpp = 4; off = 1
        }
        guard let base else { return false }
        let gw = 320, gh = 180
        var grid = [UInt8](repeating: 0, count: gw * gh)
        let p = base.assumingMemoryBound(to: UInt8.self)
        for gy in 0..<gh {
            let row = p + (gy * h / gh) * stride + off
            for gx in 0..<gw { grid[gy * gw + gx] = row[(gx * w / gw) * bpp] }
        }
        defer { prevGrid = grid }
        guard prevGrid.count == grid.count else { return false }
        var sum = 0
        for i in 0..<grid.count { sum += Int(grid[i]) - Int(prevGrid[i]) }
        let mean = Double(sum) / Double(grid.count)
        var count = 0
        for i in 0..<grid.count where abs(Double(Int(grid[i]) - Int(prevGrid[i])) - mean) > 24 { count += 1 }
        let threshold = max(config.motionPixels, baseline * 2.5)
        let moving = Double(count) > threshold
        if !moving && mode == .idle { baseline = baseline * 0.98 + Double(count) * 0.02 }
        return moving
    }

    // MARK: Pre-roll

    private func pushRing(_ pb: CVPixelBuffer, _ pts: CMTime) {
        guard let copy = copyBuffer(pb) else { return }
        ring.append((copy, pts))
        let maxCount = max(4, Int(fps * config.preRoll))
        if ring.count > maxCount { ring.removeFirst(ring.count - maxCount) }
    }

    private func copyBuffer(_ src: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(src), h = CVPixelBufferGetHeight(src), f = CVPixelBufferGetPixelFormatType(src)
        let key = "\(w)x\(h)-\(f)"
        if pool == nil || poolKey != key {
            let attrs: [String: Any] = [kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                                        kCVPixelBufferPixelFormatTypeKey as String: f,
                                        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey as String: 8] as CFDictionary, attrs as CFDictionary, &p)
            pool = p; poolKey = key; ring.removeAll()
        }
        guard let pool else { return nil }
        var dst: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, [kCVPixelBufferPoolAllocationThresholdKey as String: 400] as CFDictionary, &dst)
        guard status == kCVReturnSuccess, let d = dst else { return nil }
        CVPixelBufferLockBaseAddress(src, .readOnly); CVPixelBufferLockBaseAddress(d, [])
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly); CVPixelBufferUnlockBaseAddress(d, []) }
        if CVPixelBufferIsPlanar(src) {
            for plane in 0..<CVPixelBufferGetPlaneCount(src) {
                guard let s = CVPixelBufferGetBaseAddressOfPlane(src, plane), let t = CVPixelBufferGetBaseAddressOfPlane(d, plane) else { return nil }
                let sb = CVPixelBufferGetBytesPerRowOfPlane(src, plane), tb = CVPixelBufferGetBytesPerRowOfPlane(d, plane)
                for y in 0..<CVPixelBufferGetHeightOfPlane(src, plane) { memcpy(t + y * tb, s + y * sb, min(sb, tb)) }
            }
        } else {
            guard let s = CVPixelBufferGetBaseAddress(src), let t = CVPixelBufferGetBaseAddress(d) else { return nil }
            let sb = CVPixelBufferGetBytesPerRow(src), tb = CVPixelBufferGetBytesPerRow(d)
            for y in 0..<h { memcpy(t + y * tb, s + y * sb, min(sb, tb)) }
        }
        return d
    }

    // MARK: Writer

    private func makeWriter(width: Int, height: Int, format: OSType) -> Prepared? {
        let url = directory.appendingPathComponent("\(UUID().uuidString).mov")
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width >= 1700 ? 40_000_000 : 24_000_000,
                AVVideoMaxKeyFrameIntervalKey: 60,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        return Prepared(writer: writer, input: input, adaptor: adaptor, url: url, key: "\(width)x\(height)-\(format)")
    }

    /// Builds the next writer off the capture queue so the start of a stroke never stalls frame delivery.
    private func armIfNeeded(_ pb: CVPixelBuffer) {
        guard prepared == nil, !arming else { return }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), f = CVPixelBufferGetPixelFormatType(pb)
        arming = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let p = self?.makeWriter(width: w, height: h, format: f)
            self?.queue.async {
                guard let self else { return }
                self.arming = false
                if self.autoEnabled, self.prepared == nil { self.prepared = p } else { p?.writer.cancelWriting() }
            }
        }
    }

    private func begin(_ newMode: Mode, _ pb: CVPixelBuffer, _ pts: CMTime) {
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), f = CVPixelBufferGetPixelFormatType(pb)
        var p = prepared
        prepared = nil
        if let q = p, q.key != "\(w)x\(h)-\(f)" { q.writer.cancelWriting(); p = nil }
        guard let w0 = p ?? makeWriter(width: w, height: h, format: f) else { return }
        let first = ring.first?.1 ?? pts
        w0.writer.startSession(atSourceTime: first)
        active = w0
        mode = newMode
        startT = first.seconds; lastMotionT = pts.seconds
        pending = ring
        ring.removeAll()
        drain()
        append(pb, pts)
        onRecordingChanged?(true)
    }

    private func append(_ pb: CVPixelBuffer, _ pts: CMTime) {
        guard let a = active, a.writer.status == .writing else { return }
        if pending.isEmpty, a.input.isReadyForMoreMediaData {
            a.adaptor.append(pb, withPresentationTime: pts)
            return
        }
        // Encoder busy: keep our own copy (so the camera's buffer pool is released) and feed it in order.
        if pending.count < 900, let copy = copyBuffer(pb) { pending.append((copy, pts)) }
        drain()
    }

    private func drain() {
        guard let a = active, a.writer.status == .writing else { pending.removeAll(); return }
        while let f = pending.first, a.input.isReadyForMoreMediaData {
            a.adaptor.append(f.0, withPresentationTime: f.1)
            pending.removeFirst()
        }
    }

    private func finish() {
        guard let a = active else { return }
        // Flush anything still waiting for the encoder (bounded wait).
        let deadline = Date().addingTimeInterval(3)
        while !pending.isEmpty, Date() < deadline {
            if a.input.isReadyForMoreMediaData, a.writer.status == .writing { a.adaptor.append(pending[0].0, withPresentationTime: pending[0].1); pending.removeFirst() }
            else { usleep(1000) }
        }
        pending.removeAll()
        active = nil
        let wasAuto = mode == .auto
        mode = .idle
        cooldownUntil = (lastT ?? 0) + config.cooldown
        streak = 0; ring.removeAll()
        let completion = stopCompletion; stopCompletion = nil
        a.input.markAsFinished()
        onRecordingChanged?(false)
        a.writer.finishWriting { [weak self] in
            let ok = a.writer.status == .completed
            if !ok { try? FileManager.default.removeItem(at: a.url) }
            if let completion { completion(ok ? a.url : nil) }
            else if ok { self?.onClip?(a.url, wasAuto) }
        }
    }
}
