import Foundation
import AVFoundation
import SwiftUI
import UIKit
import Observation

/// Owns the capture session. The camera runs continuously; strokes are cut out automatically (see `StrokeCapturer`),
/// or you can still record manually. Frames are always delivered landscape, matching the interface orientation.
@Observable
final class CameraRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let dataOutput = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "puttlab.camera.video", qos: .userInteractive)
    private let capturer: StrokeCapturer
    private var configured = false
    private var observers: [NSObjectProtocol] = []

    // UI state (main thread)
    var isRecording = false
    var cameraAvailable = true
    var statusText = "Starting camera…"
    var formatText = ""
    var recordingSeconds = 0.0
    var sessionRunning = false
    /// Live check that the mat and every sticker/ball can be seen. `isReady` is debounced so the green light doesn't flicker.
    var readiness = Readiness()
    var isReady = false
    @ObservationIgnored private var goodStreak = 0
    @ObservationIgnored private var badStreak = 0
    private let probeQueue = DispatchQueue(label: "puttlab.readiness", qos: .utility)
    private let settingsLock = NSLock()
    private var _probeSettings = AppSettings()
    var probeSettings: AppSettings {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _probeSettings }
        set { settingsLock.lock(); _probeSettings = newValue; settingsLock.unlock() }
    }
    /// One preview layer for the whole app, moved between screens. Re-attaching previews to a running session is slow and froze the UI.
    let previewLayer = AVCaptureVideoPreviewLayer()
    private var timer: Timer?

    /// Auto-capture on/off (user preference).
    var autoCapture: Bool = UserDefaults.standard.object(forKey: "puttlab.autoCapture") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoCapture, forKey: "puttlab.autoCapture"); applyAuto() }
    }
    /// 0 = high sensitivity ... 2 = low.
    var sensitivity: Int = UserDefaults.standard.object(forKey: "puttlab.sensitivity") as? Int ?? 1 {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "puttlab.sensitivity"); applySensitivity() }
    }

    /// The screen currently showing the camera claims auto-captured clips.
    private var owner: String?
    private var onStroke: ((URL) -> Void)?

    static var clipsDirectory: URL {
        let d = URL.documentsDirectory.appendingPathComponent("Clips", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    override init() {
        capturer = StrokeCapturer(queue: videoQueue, directory: Self.clipsDirectory)
        super.init()
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspect
        capturer.onProbe = { [weak self] frame in
            self?.probeQueue.async {
                guard let self else { return }
                let result = ReadinessChecker.check(frame, settings: self.probeSettings)
                DispatchQueue.main.async { self.applyReadiness(result) }
                self.capturer.probeFinished()
            }
        }
        capturer.onRecordingChanged = { [weak self] on in
            DispatchQueue.main.async { self?.recordingChanged(on) }
        }
        capturer.onClip = { [weak self] url, auto in
            DispatchQueue.main.async {
                guard let self else { return }
                if auto, let handler = self.onStroke { handler(url) } else { try? FileManager.default.removeItem(at: url) }
            }
        }
        applySensitivity()
    }

    // MARK: Screens claim the camera

    func claim(_ id: String, onStroke: @escaping (URL) -> Void) {
        owner = id; self.onStroke = onStroke
        applyAuto()
        Task { await start() }
    }

    func release(_ id: String) {
        guard owner == id else { return }
        owner = nil; onStroke = nil
        applyAuto()
    }

    private func applyReadiness(_ r: Readiness) {
        readiness = r
        if r.allGood { goodStreak += 1; badStreak = 0 } else { badStreak += 1; goodStreak = 0 }
        if goodStreak >= 2 { isReady = true } else if badStreak >= 2 { isReady = false }
    }

    private func applyAuto() {
        capturer.setProbe(owner != nil && cameraAvailable)
        if owner == nil { isReady = false; goodStreak = 0; badStreak = 0 }
 capturer.setAuto(autoCapture && owner != nil && cameraAvailable) }

    private func applySensitivity() {
        let pixels = [6.0, 12.0, 28.0][min(max(sensitivity, 0), 2)]
        videoQueue.async { self.capturer.config.motionPixels = pixels }
    }

    // MARK: Session

    func start() async {
        if configured {
            if !session.isRunning { startSession() }
            return
        }
        #if targetEnvironment(simulator)
        cameraAvailable = false
        statusText = "No camera in the Simulator. Import a video or run the demo stroke."
        return
        #else
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .video)
        default: granted = false
        }
        guard granted else { cameraAvailable = false; statusText = "Camera access is off. Enable it in Settings > PuttLab."; return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            cameraAvailable = false; statusText = "No back camera found."; return
        }
        // We never record audio. Stop the capture session from touching the app's audio session,
        // which the metronome uses (this is what used to knock the camera out when a drill opened).
        session.automaticallyConfiguresApplicationAudioSession = false
        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        if session.canAddInput(input) { session.addInput(input) }
        dataOutput.alwaysDiscardsLateVideoFrames = true
        dataOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(dataOutput) { session.addOutput(dataOutput) }
        session.commitConfiguration()
        configureFormat(device)
        updateRotation()
        observeSession()
        configured = true
        cameraAvailable = true
        statusText = "Ready"
        startSession()
        applyAuto()
        #endif
    }

    private func startSession() {
        let s = session
        DispatchQueue.global(qos: .userInitiated).async {
            if !s.isRunning { s.startRunning() }
            DispatchQueue.main.async { self.sessionRunning = s.isRunning }
        }
    }

    func stopSession() {
        let s = session
        DispatchQueue.global(qos: .userInitiated).async {
            if s.isRunning { s.stopRunning() }
            DispatchQueue.main.async { self.sessionRunning = false }
        }
    }

    private func observeSession() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
            // Restart after a runtime error (media services reset etc.).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.startSession() }
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
            self?.startSession()
        })
        observers.append(nc.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.updateRotation() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.configured else { return }
            self.startSession(); self.updateRotation()
        })
        observers.append(nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stopSession()
        })
    }

    /// Frames are delivered upright for the current landscape interface orientation.
    static var interfaceRotationAngle: CGFloat {
        let o = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.interfaceOrientation
        return o == .landscapeLeft ? 180 : 0
    }

    private func updateRotation() {
        let angle = Self.interfaceRotationAngle
        if let pc = previewLayer.connection, pc.isVideoRotationAngleSupported(angle), pc.videoRotationAngle != angle { pc.videoRotationAngle = angle }
        guard !isRecording, let c = dataOutput.connection(with: .video) else { return }
        if c.isVideoRotationAngleSupported(angle), c.videoRotationAngle != angle { c.videoRotationAngle = angle }
    }

    /// Prefers 1280x720 at the highest frame rate (240 fps where available): half the data of 1080p, ample for a 1 m mat.
    private func configureFormat(_ device: AVCaptureDevice) {
        var best: (AVCaptureDevice.Format, Double, Int32)?
        for f in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard dims.width <= 1920, dims.width >= 1280 else { continue }
            guard let maxRate = f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() else { continue }
            let rate = min(maxRate, 240)
            // Higher rate wins; at equal rate prefer 1280 wide.
            if best == nil || rate > best!.1 || (rate == best!.1 && dims.width < best!.2) { best = (f, rate, dims.width) }
        }
        guard let (format, rate, width) = best else { return }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            let d = CMTime(value: 1, timescale: CMTimeScale(rate))
            device.activeVideoMinFrameDuration = d
            device.activeVideoMaxFrameDuration = d
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            if #available(iOS 18.0, *), device.isExposureModeSupported(.continuousAutoExposure) {
                device.activeMaxExposureDuration = CMTime(value: 1, timescale: 1000)
            }
            device.unlockForConfiguration()
            formatText = "\(width == 1280 ? 720 : 1080)p · \(Int(rate)) fps"
        } catch {
            formatText = "default format"
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        capturer.ingest(pb, CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    // MARK: Manual recording

    private func recordingChanged(_ on: Bool) {
        isRecording = on
        timer?.invalidate(); timer = nil
        if on {
            recordingSeconds = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.recordingSeconds += 0.1 }
        } else {
            updateRotation()
        }
    }

    func startRecording() { capturer.startManual() }

    func stopRecording() async -> URL? {
        await withCheckedContinuation { cont in capturer.stopManual { cont.resume(returning: $0) } }
    }

    /// Records a short clip, used for grabbing a still for calibration.
    func recordShortClip(seconds: Double = 0.6) async -> URL? {
        startRecording()
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        return await stopRecording()
    }
}

/// Live camera preview. Shows the recorder's single shared preview layer, letterboxed so you see exactly what is recorded.
struct CameraPreview: UIViewRepresentable {
    let layer: AVCaptureVideoPreviewLayer

    final class PreviewView: UIView {
        var shared: AVCaptureVideoPreviewLayer?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let l = shared else { return }
            l.removeFromSuperlayer()
            layer.addSublayer(l)
            l.frame = bounds
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            shared?.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.shared = layer
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
