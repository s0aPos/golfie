import Foundation
import AVFoundation
import Vision
import SwiftUI
import Observation

/// Vision body-pose detection, shared by the live camera and clip analysis.
enum PoseVision {
    static let jointMap: [(VNHumanBodyPoseObservation.JointName, Joint)] = [
        (.nose, .nose), (.leftEye, .leftEye), (.rightEye, .rightEye), (.leftEar, .leftEar), (.rightEar, .rightEar),
        (.neck, .neck), (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.root, .root), (.leftHip, .leftHip), (.rightHip, .rightHip), (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]

    /// Detects the most prominent person. Coordinates come back in height units, y up.
    static func pose(in pb: CVPixelBuffer, t: Double, orientation: CGImagePropertyOrientation = .up,
                     minConfidence: Float = 0.3) -> PoseFrame? {
        let req = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: orientation)
        guard (try? handler.perform([req])) != nil, let obs = req.results, !obs.isEmpty else { return nil }
        // Biggest body in frame (the golfer, not someone walking past behind).
        let best = obs.max { area($0) < area($1) }!
        var w = Double(CVPixelBufferGetWidth(pb)), h = Double(CVPixelBufferGetHeight(pb))
        if [.left, .right, .leftMirrored, .rightMirrored].contains(orientation) { swap(&w, &h) }
        let aspect = w / h
        var joints: [Joint: CGPoint] = [:]
        for (vn, j) in jointMap {
            if let p = try? best.recognizedPoint(vn), p.confidence >= minConfidence {
                joints[j] = CGPoint(x: p.location.x * aspect, y: p.location.y)
            }
        }
        return joints.isEmpty ? nil : PoseFrame(t: t, joints: joints)
    }

    private static func area(_ o: VNHumanBodyPoseObservation) -> CGFloat {
        guard let pts = try? o.recognizedPoints(.all).values.filter({ $0.confidence > 0.3 }), pts.count > 2 else { return 0 }
        let xs = pts.map(\.location.x), ys = pts.map(\.location.y)
        return (xs.max()! - xs.min()!) * (ys.max()! - ys.min()!)
    }
}

/// Portrait camera for swings: delivers pose frames continuously and can record what it sees.
@Observable
final class SwingCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let previewLayer = AVCaptureVideoPreviewLayer()
    private let output = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "golfie.swingcam.video", qos: .userInteractive)
    private let poseQueue = DispatchQueue(label: "golfie.swingcam.pose", qos: .userInitiated)
    @ObservationIgnored private var poseBusy = false
    @ObservationIgnored private var lastPoseT = -1.0
    @ObservationIgnored private var writer: ClipWriter?
    @ObservationIgnored private var configured = false

    var available = true
    var status = "Starting camera…"
    var fps: Double = 0
    var formatText = ""
    var isRecording = false
    var recordingStarted: Date?
    var aspect: CGFloat = 9.0 / 16.0
    /// Pose detection on/off (off in record-only mode to save battery).
    @ObservationIgnored var detectPoses = true
    /// Max pose detections per second.
    @ObservationIgnored var poseRate = 30.0
    /// Called on the main thread for each detected pose (nil when nobody is found).
    @ObservationIgnored var onPose: ((PoseFrame?) -> Void)?

    let maxFPS: Double
    init(maxFPS: Double = 120) { self.maxFPS = maxFPS }

    func start() async {
        if configured { run(); return }
        #if targetEnvironment(simulator)
        available = false
        status = "No camera in the Simulator."
        #else
        var granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { granted = await AVCaptureDevice.requestAccess(for: .video) }
        guard granted else { available = false; status = "Camera access is off. Turn it on in Settings › Golfie."; return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { available = false; status = "No back camera found."; return }
        session.automaticallyConfiguresApplicationAudioSession = false
        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        if session.canAddInput(input) { session.addInput(input) }
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspect
        configureFormat(device)
        rotate()
        configured = true
        status = "Ready"
        run()
        #endif
    }

    private func run() {
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { if !s.isRunning { s.startRunning() } }
    }

    func stop() {
        if isRecording { stopRecording { _ in } }
        let s = session
        DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
    }

    /// Frames upright for portrait.
    private func rotate() {
        let angle: CGFloat = 90
        if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        if let c = previewLayer.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
    }

    /// 1280×720 at the highest rate up to maxFPS (120/240 gives slow motion).
    private func configureFormat(_ device: AVCaptureDevice) {
        var best: (AVCaptureDevice.Format, Double, Int32)?
        for f in device.formats {
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard d.width >= 1280, d.width <= 1920 else { continue }
            guard let mr = f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() else { continue }
            let rate = min(mr, maxFPS)
            if best == nil || rate > best!.1 || (rate == best!.1 && d.width < best!.2) { best = (f, rate, d.width) }
        }
        guard let (format, rate, width) = best, (try? device.lockForConfiguration()) != nil else { return }
        device.activeFormat = format
        let dur = CMTime(value: 1, timescale: CMTimeScale(rate))
        device.activeVideoMinFrameDuration = dur
        device.activeVideoMaxFrameDuration = dur
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        device.unlockForConfiguration()
        fps = rate
        formatText = "\(width == 1280 ? 720 : 1080)p · \(Int(rate)) fps"
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        writer?.append(pb, pts)
        let t = pts.seconds
        guard detectPoses, !poseBusy, t - lastPoseT >= 1 / poseRate - 0.002 else { return }
        poseBusy = true
        lastPoseT = t
        let a = CGFloat(CVPixelBufferGetWidth(pb)) / CGFloat(CVPixelBufferGetHeight(pb))
        poseQueue.async { [weak self] in
            let pose = PoseVision.pose(in: pb, t: t)
            DispatchQueue.main.async {
                guard let self else { return }
                self.poseBusy = false
                if self.aspect != a { self.aspect = a }
                self.onPose?(pose)
            }
        }
    }

    // MARK: Recording

    func startRecording() {
        guard !isRecording else { return }
        let url = SwingClip.directory.appendingPathComponent("\(UUID().uuidString).mov")
        let w = ClipWriter(url: url, fps: fps)
        videoQueue.async { self.writer = w }
        isRecording = true
        recordingStarted = .now
    }

    /// Finishes the file; the completion gets its URL (nil if nothing was written).
    func stopRecording(_ done: @escaping (URL?) -> Void) {
        guard isRecording else { done(nil); return }
        isRecording = false
        recordingStarted = nil
        videoQueue.async {
            let w = self.writer
            self.writer = nil
            guard let w else { DispatchQueue.main.async { done(nil) }; return }
            w.finish { url in DispatchQueue.main.async { done(url) } }
        }
    }
}

/// Writes camera frames to a .mov. Used on the camera's video queue only.
final class ClipWriter {
    let url: URL
    let fps: Double
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var started = false

    init(url: URL, fps: Double) { self.url = url; self.fps = fps }

    func append(_ pb: CVPixelBuffer, _ pts: CMTime) {
        if writer == nil { setUp(width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)) }
        guard let writer, let input, let adaptor, writer.status == .writing else { return }
        if !started { writer.startSession(atSourceTime: pts); started = true }
        if input.isReadyForMoreMediaData { adaptor.append(pb, withPresentationTime: pts) }
    }

    private func setUp(width: Int, height: Int) {
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000, AVVideoExpectedSourceFrameRateKey: Int(fps)],
        ])
        i.expectsMediaDataInRealTime = true
        guard w.canAdd(i) else { return }
        w.add(i)
        guard w.startWriting() else { return }
        writer = w; input = i
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: nil)
    }

    func finish(_ done: @escaping (URL?) -> Void) {
        guard let writer, let input, started else { self.writer?.cancelWriting(); done(nil); return }
        input.markAsFinished()
        writer.finishWriting { [url] in done(writer.status == .completed ? url : nil) }
    }
}

/// Shows a capture preview layer.
struct SwingPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer
    final class V: UIView {
        var l: AVCaptureVideoPreviewLayer?
        override func layoutSubviews() {
            super.layoutSubviews()
            if let l, l.superlayer !== layer { layer.addSublayer(l) }
            CATransaction.begin(); CATransaction.setDisableActions(true)
            l?.frame = bounds
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> V { let v = V(); v.l = layer; v.backgroundColor = .black; return v }
    func updateUIView(_ v: V, context: Context) { v.setNeedsLayout() }
}

/// Draws a pose skeleton. Pose coordinates are height units (x scaled by aspect), y up;
/// `rect` is where the video is drawn on screen.
struct SkeletonOverlay: View {
    var frame: PoseFrame?
    var aspect: CGFloat          // video width / height
    var color: Color = Neu.accent

    static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.neck, .nose),
    ]

    var body: some View {
        Canvas { ctx, size in
            guard let f = frame else { return }
            let rect = Self.videoRect(in: size, aspect: aspect)
            func pt(_ p: CGPoint) -> CGPoint {
                CGPoint(x: rect.minX + p.x / aspect * rect.width, y: rect.maxY - p.y * rect.height)
            }
            var path = Path()
            for (a, b) in Self.bones { if let p = f[a], let q = f[b] { path.move(to: pt(p)); path.addLine(to: pt(q)) } }
            ctx.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            for (_, p) in f.joints {
                let c = pt(p)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.white))
            }
            if let h = f.head {
                let c = pt(h)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28)), with: .color(color), lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
    }

    /// Aspect-fit rectangle of the video inside `size`.
    static func videoRect(in size: CGSize, aspect: CGFloat) -> CGRect {
        guard aspect > 0, size.width > 0, size.height > 0 else { return .zero }
        if size.width / size.height > aspect {
            let w = size.height * aspect
            return CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
        } else {
            let h = size.width / aspect
            return CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
        }
    }
}
