import SwiftUI
import PhotosUI

struct CaptureView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(CameraRecorder.self) private var recorder
    @Environment(StrokeStore.self) private var strokes
    @Environment(AnalysisService.self) private var analysis
    @Environment(Metronome.self) private var metronome

    @State private var lastRecord: StrokeRecord?
    @State private var resultToShow: StrokeRecord?
    @State private var picked: PhotosPickerItem?
    @State private var showMetronome = false
    @State private var errorText: String?
    @State private var demoBusy = false
    private let ownerID = "capture"

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black)
            if recorder.cameraAvailable {
                CameraPreview(layer: recorder.previewLayer)
                calibrationOverlay
                ReadinessOverlay()
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "video.slash").font(.system(size: 30)).foregroundStyle(Neu.textSecondary)
                        .frame(width: 64, height: 64).neuInset(radius: 18)
                    Text(recorder.statusText).font(.rounded(14)).multilineTextAlignment(.center).frame(maxWidth: 360)
                        .foregroundStyle(Neu.textSecondary)
                    Text("Use the wand for a demo stroke, or import a video.").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
            }

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    statusChip
                    chip(setupSummary, setupReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", warn: !setupReady)
                    Spacer()
                }
                Spacer()
                VStack(spacing: 12) {
                    if !recorder.autoCapture || recorder.isRecording {
                        HStack(spacing: 8) {
                            if recorder.isRecording {
                                Text(String(format: "%.1f s", recorder.recordingSeconds))
                                    .font(.rounded(12, .bold).monospacedDigit()).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 4).background(Neu.negative, in: Capsule())
                            }
                            Button { Task { await toggleRecording() } } label: { recordButton }
                                .buttonStyle(PressButtonStyle())
                                .accessibilityLabel(recorder.isRecording ? "Stop recording" : "Start recording")
                                .disabled(!recorder.cameraAvailable)
                        }
                    }
                    Spacer(minLength: 0)
                    Button { showMetronome = true } label: { roundButton("metronome", metronome.isOn ? "\(Int(metronome.bpm))" : nil, active: metronome.isOn) }
                        .buttonStyle(PressButtonStyle())
                        .accessibilityLabel("Metronome").accessibilityValue(metronome.isOn ? "On, \(Int(metronome.bpm)) beats per minute" : "Off")
                    Button { recorder.autoCapture.toggle() } label: { roundButton("record.circle", nil, active: recorder.autoCapture) }
                        .buttonStyle(PressButtonStyle())
                        .accessibilityLabel("Auto-capture").accessibilityValue(recorder.autoCapture ? "On" : "Off")
                    PhotosPicker(selection: $picked, matching: .videos) { roundButton("photo.on.rectangle", nil) }
                        .accessibilityLabel("Import video")
                    Button { Task { await runDemo() } } label: { roundButton(demoBusy ? "hourglass" : "wand.and.stars", nil) }
                        .buttonStyle(PressButtonStyle()).disabled(demoBusy)
                        .accessibilityLabel("Run demo stroke")
                }
            }
            .padding(14)

            VStack(spacing: 8) {
                Spacer()
                if let t = analysis.toast {
                    Text(t).font(.rounded(13, .medium)).padding(.horizontal, 14).padding(.vertical, 8).neuGlass().transition(.opacity)
                }
                if let r = lastRecord { LastStrokeCard(record: r, onDetails: { resultToShow = r }, onDismiss: { lastRecord = nil }) }
            }
            .padding(.horizontal, 60).padding(.bottom, 10)
            .animation(.easeInOut(duration: 0.2), value: analysis.toast)
            .animation(.easeInOut(duration: 0.25), value: lastRecord?.id)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.vertical, 10).padding(.trailing, 10)
        .task {
            recorder.probeSettings = store.settings
            try? await Task.sleep(nanoseconds: 300_000_000)      // let the tab switch finish first
            recorder.claim(ownerID) { url in handle(url, auto: true) }
        }
        .onDisappear { recorder.release(ownerID) }
        .onChange(of: store.settings) { _, new in recorder.probeSettings = new }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let movie = try? await item.loadTransferable(type: MovieFile.self) { handle(movie.url, auto: false) }
                picked = nil
            }
        }
        .alert("Couldn't analyse that stroke", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK") {}
        } message: { Text(errorText ?? "") }
        .sheet(isPresented: $showMetronome) {
            ScrollView { MetronomeControls().padding(20) }
                .background(Neu.base.ignoresSafeArea())
                .presentationDetents([.medium])
                .presentationBackground(Neu.base)
        }
        .fullScreenCover(item: $resultToShow) { rec in
            NavigationStack { ResultView(record: rec, onClose: { resultToShow = nil }).toolbar(.hidden, for: .navigationBar) }
        }
    }

    // MARK: Pieces

    private var statusChip: some View {
        Group {
            if recorder.isRecording {
                Label("Capturing stroke…", systemImage: "circle.fill").foregroundStyle(Neu.negative)
            } else if analysis.isRunning || analysis.queued > 0 {
                Label("Analysing\(analysis.queued > 1 ? " (\(analysis.queued))" : "")…", systemImage: "waveform").foregroundStyle(Neu.text)
            } else if recorder.autoCapture && recorder.cameraAvailable {
                Label("Ready · just putt", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(Neu.positive)
            } else {
                Label(recorder.formatText.isEmpty ? recorder.statusText : recorder.formatText, systemImage: "camera").foregroundStyle(Neu.text)
            }
        }
        .font(.rounded(12, .semibold)).padding(.horizontal, 12).padding(.vertical, 7).neuGlass()
    }

    private var setupReady: Bool {
        let c = store.settings.colors
        return (c[.heel] != nil && c[.toe] != nil) && (store.settings.autoDetectMat || store.settings.calibration != nil)
    }

    private var setupSummary: String {
        setupReady ? "\(recorder.formatText.isEmpty ? "Setup ready" : recorder.formatText) · \(store.settings.handedness == .right ? "RH" : "LH") · target \(store.settings.targetDirection.rawValue.lowercased())" : "Finish Setup: mat + sticker colours"
    }

    private func chip(_ text: String, _ icon: String, warn: Bool = false) -> some View {
        Label(text, systemImage: icon).font(.rounded(12, .semibold)).foregroundStyle(warn ? Color.yellow : Neu.text)
            .padding(.horizontal, 12).padding(.vertical, 7).neuGlass()
    }

    private func roundButton(_ icon: String, _ label: String?, active: Bool = false) -> some View {
        Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46)
            .foregroundStyle(active ? Neu.accent : Neu.text)
            .neuGlass(Circle())
            .overlay(Circle().stroke(active ? Neu.accent.opacity(0.7) : .clear, lineWidth: 1.5))
            .overlay(alignment: .bottom) {
                if let label {
                    Text(label).font(.rounded(10, .bold)).foregroundStyle(Neu.base)
                        .padding(.horizontal, 5).background(Neu.accent, in: Capsule()).offset(y: 7)
                }
            }
    }

    private var recordButton: some View {
        ZStack {
            Circle().fill(Neu.base.opacity(0.82)).frame(width: 60, height: 60)
            Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3).frame(width: 56, height: 56)
            if recorder.isRecording { RoundedRectangle(cornerRadius: 5).fill(Neu.negative).frame(width: 20, height: 20) }
            else { Circle().fill(Neu.negative).frame(width: 42, height: 42) }
        }
        .shadow(color: .black.opacity(0.45), radius: 8, x: 3, y: 3)
    }

    /// The saved mat outline drawn over the live preview, to help line the phone up.
    @ViewBuilder private var calibrationOverlay: some View {
        if let cal = store.settings.calibration {
            GeometryReader { geo in
                let iw = Double(cal.frameWidth), ih = Double(cal.frameHeight)
                let s = min(Double(geo.size.width) / iw, Double(geo.size.height) / ih)
                let ox = (Double(geo.size.width) - iw * s) / 2, oy = (Double(geo.size.height) - ih * s) / 2
                Path { p in
                    p.addLines(cal.corners.map { CGPoint(x: ox + $0.x * s, y: oy + $0.y * s) }); p.closeSubpath()
                }.stroke(Color.yellow.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: Logic

    private func toggleRecording() async {
        if recorder.isRecording {
            if let url = await recorder.stopRecording() { handle(url, auto: false) }
        } else {
            recorder.startRecording()
        }
    }

    private func handle(_ url: URL, auto: Bool, settings: AppSettings? = nil) {
        analysis.submit(url: url, settings: settings ?? store.settings, auto: auto,
                        tag: { metronome.tag(&$0) },
                        onResult: { m in
            let rec = StrokeRecord(videoFile: url.lastPathComponent, metrics: m)
            strokes.add(rec)
            lastRecord = rec
            Haptics.captured()
            if !auto { resultToShow = rec }
        }, onFailure: { errorText = $0 })
    }

    /// Renders a fake stroke off the main thread, then analyses it like a real one.
    private func runDemo() async {
        demoBusy = true
        defer { demoBusy = false }
        let url = CameraRecorder.clipsDirectory.appendingPathComponent("demo-\(UUID().uuidString).mp4")
        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            var gen = SyntheticStroke()
            gen.faceImpact = Double.random(in: -2.5...2.5)
            gen.pathImpact = Double.random(in: -2...2)
            gen.impactOffset = Double.random(in: -8...8)
            gen.backTime = Double.random(in: 0.45...0.7)
            gen.backLength = Double.random(in: 90...150)
            return (try? await gen.makeVideo(at: url)) != nil
        }.value
        if ok { handle(url, auto: false, settings: SyntheticStroke.demoSettings()) }
    }
}

/// Compact summary of the latest stroke, shown over the live camera so you can keep putting.
struct LastStrokeCard: View {
    let record: StrokeRecord
    var onDetails: () -> Void
    var onDismiss: () -> Void
    private var m: StrokeMetrics { record.metrics }

    var body: some View {
        HStack(spacing: 16) {
            stat("Face", Fmt.num(m.faceAtImpact.map { abs($0) }, 1, "°"), m.faceAtImpact.map { $0 > 0.05 ? "open" : ($0 < -0.05 ? "closed" : "") })
            stat("Path", Fmt.num((m.pathImpactZone ?? m.pathAtImpact).map { abs($0) }, 1, "°"), (m.pathImpactZone ?? m.pathAtImpact).map { $0 > 0.05 ? "in-out" : ($0 < -0.05 ? "out-in" : "") })
            stat("Start", Fmt.num(m.startLineRight.map { abs($0) }, 1, "°"), m.startLineRight.map { $0 > 0.05 ? "right" : ($0 < -0.05 ? "left" : "") })
            stat("Strike", Fmt.num(m.impactOffset.map { abs($0) }, 0, " mm"), m.impactOffset.map { $0 > 0.5 ? "toe" : ($0 < -0.5 ? "heel" : "") })
            stat("Speed", Fmt.num(m.headSpeedImpact, 2, " m/s"), nil)
            stat("Tempo", m.tempoRatio.map { String(format: "%.1f:1", $0) } ?? "—", nil)
            if let s = m.score {
                Text("\(Int(s.rounded()))").font(.rounded(24, .heavy)).foregroundStyle(puttScoreColor(s))
                    .frame(width: 52, height: 44).neuInset(radius: 12)
            }
            Button(action: onDetails) {
                Text("Analysis").font(.rounded(13, .bold)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 10)
            }
            .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.accent))
            Button { onDismiss() } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }
                .buttonStyle(.plain).foregroundStyle(Neu.textSecondary).accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .neuGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func stat(_ title: String, _ value: String, _ note: String?) -> some View {
        VStack(spacing: 1) {
            Text(title).font(.rounded(10, .semibold)).foregroundStyle(Neu.textSecondary)
            Text(value).font(.rounded(14, .bold).monospacedDigit())
            Text(note ?? " ").font(.rounded(10)).foregroundStyle(Neu.textSecondary)
        }
    }
}
