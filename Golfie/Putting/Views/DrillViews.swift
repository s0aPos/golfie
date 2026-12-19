import SwiftUI
import PhotosUI

/// Completed-drill counts, stored locally.
@Observable
final class DrillProgress {
    private(set) var completions: [String: Int] = [:]
    init() {
        completions = (UserDefaults.standard.dictionary(forKey: PuttingStorage.drillKey) as? [String: Int]) ?? [:]
    }
    func complete(_ id: String) {
        completions[id, default: 0] += 1
        UserDefaults.standard.set(completions, forKey: PuttingStorage.drillKey)
    }
}

// MARK: - Metronome controls

struct MetronomeControls: View {
    @Environment(Metronome.self) private var metronome

    var body: some View {
        @Bindable var metronome = metronome
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Metronome", systemImage: "metronome").font(.rounded(15, .bold))
                Spacer()
                Toggle("", isOn: $metronome.isOn).labelsHidden()
            }
            NeuRow(title: "\(Int(metronome.bpm)) bpm · \(Int(metronome.beatSeconds * 1000)) ms") {
                Stepper("", value: $metronome.bpm, in: 40...200, step: 2).labelsHidden()
            }
            NeuRow(title: "Backswing \(metronome.backBeats) beats") {
                Stepper("", value: $metronome.backBeats, in: 1...4).labelsHidden()
            }
            NeuRow(title: "Through \(metronome.forwardBeats) beat\(metronome.forwardBeats > 1 ? "s" : "")") {
                Stepper("", value: $metronome.forwardBeats, in: 1...3).labelsHidden()
            }
            NeuNote("Accent = start of the backswing and impact. Reach the top after \(metronome.backBeats) beats (\(Int(Double(metronome.backBeats) * metronome.beatSeconds * 1000)) ms), then hit the ball on the next accent.")
        }
    }
}

// MARK: - Drill list

struct DrillsView: View {
    @Environment(DrillProgress.self) private var progress

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Text("Putting Drills").font(.rounded(28, .heavy))
                        Spacer()
                        Text("\(progress.completions.values.reduce(0, +)) completed")
                            .font(.rounded(13, .semibold)).foregroundStyle(Neu.textSecondary)
                    }
                    ForEach(DrillCategory.allCases) { cat in
                        VStack(alignment: .leading, spacing: 12) {
                            Label(cat.rawValue.uppercased(), systemImage: cat.icon)
                                .font(.rounded(12, .bold)).tracking(1.1).foregroundStyle(Neu.textSecondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 14)], spacing: 14) {
                                ForEach(DrillCatalog.all.filter { $0.category == cat }) { d in
                                    NavigationLink { DrillSessionView(drill: d) } label: { card(d) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Neu.base.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func card(_ d: Drill) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(d.name).font(.rounded(16, .bold))
                if d.metronome != nil { Image(systemName: "metronome").font(.caption).foregroundStyle(Neu.textSecondary) }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(0..<3) { i in
                        Image(systemName: i < d.level ? "star.fill" : "star").font(.system(size: 10)).foregroundStyle(.yellow)
                    }
                }
            }
            Text(d.blurb).font(.rounded(12)).foregroundStyle(Neu.textSecondary).lineLimit(2, reservesSpace: true)
            HStack {
                Text(d.consecutive ? "Pass \(d.passesNeeded) in a row" : "Pass \(d.passesNeeded) of up to \(d.maxAttempts)")
                    .font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                Spacer()
                if let n = progress.completions[d.id], n > 0 {
                    Label("\(n)", systemImage: "checkmark.seal.fill").font(.rounded(12, .bold)).foregroundStyle(Neu.accent)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .neuRaised(radius: 18, depth: 5)
        .foregroundStyle(Neu.text)
    }
}

// MARK: - Drill session

struct DrillSessionView: View {
    let drill: Drill
    /// When set (a Golfie library drill), leaving hands back the result instead of just closing.
    var onExit: ((_ passes: Int, _ attempts: Int, _ bestStreak: Int) -> Void)? = nil

    @Environment(SettingsStore.self) private var store
    @Environment(CameraRecorder.self) private var recorder
    @Environment(StrokeStore.self) private var strokes
    @Environment(AnalysisService.self) private var analysis
    @Environment(Metronome.self) private var metronome
    @Environment(DrillProgress.self) private var progress
    @Environment(\.dismiss) private var dismiss

    @State private var attempt = 0
    @State private var passes = 0
    @State private var streak = 0
    @State private var history: [Bool] = []
    @State private var last: [CriterionResult] = []
    @State private var lastRecord: StrokeRecord?
    @State private var finished = false
    @State private var showError = false
    @State private var errorText = ""
    @State private var picked: PhotosPickerItem?
    @State private var showResult = false
    @State private var demoBusy = false
    @State private var infinite = false
    @State private var bestStreak = 0
    private let ownerID = "drill"

    private var step: DrillStep { drill.step(forAttempt: attempt) }
    private var outOfAttempts: Bool { !infinite && attempt >= drill.maxAttempts && !finished }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.black)
                if recorder.cameraAvailable { CameraPreview(layer: recorder.previewLayer); ReadinessOverlay() }
                else {
                    VStack(spacing: 6) {
                        Image(systemName: "video.slash").font(.title)
                        Text("No camera here. Use Import or Demo.").font(.rounded(13))
                    }.foregroundStyle(Neu.textSecondary)
                }
                VStack {
                    HStack {
                        Button { if let onExit { onExit(passes, attempt, bestStreak) } else { dismiss() } } label: {
                            Label(onExit == nil ? "Drills" : "Done", systemImage: "chevron.left").font(.rounded(13, .bold))
                                .padding(.horizontal, 12).padding(.vertical, 8).neuGlass()
                        }
                        .buttonStyle(PressButtonStyle())
                        Group {
                            if recorder.isRecording { Label("Capturing stroke…", systemImage: "circle.fill").foregroundStyle(Neu.negative) }
                            else if analysis.isRunning || analysis.queued > 0 { Label("Analysing…", systemImage: "waveform") }
                            else if recorder.autoCapture && recorder.cameraAvailable { Label("Ready · just putt", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(Neu.positive) }
                        }
                        .font(.rounded(12, .semibold)).padding(.horizontal, 12).padding(.vertical, 7).neuGlass()
                        Spacer()
                    }
                    if let t = analysis.toast { Text(t).font(.rounded(13)).padding(8).neuGlass() }
                    Spacer()
                }.padding(10)
                VStack {
                    Spacer()
                    HStack(spacing: 28) {
                        PhotosPicker(selection: $picked, matching: .videos) { smallButton("photo.on.rectangle", "Import") }
                        if !recorder.autoCapture || recorder.isRecording {
                            Button { Task { await toggleRecording() } } label: { recordButton }
                                .buttonStyle(PressButtonStyle())
                                .accessibilityLabel(recorder.isRecording ? "Stop recording" : "Start recording")
                                .disabled(!recorder.cameraAvailable || finished || outOfAttempts)
                        }
                        Button { recorder.autoCapture.toggle() } label: { smallButton("record.circle", recorder.autoCapture ? "Auto" : "Manual") }
                            .buttonStyle(PressButtonStyle())
                        Button { Task { await runDemo() } } label: { smallButton("wand.and.stars", demoBusy ? "…" : "Demo") }
                            .buttonStyle(PressButtonStyle())
                            .disabled(demoBusy || finished || outOfAttempts)
                    }
                    .padding(.bottom, 12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            panel.frame(width: 320)
        }
        .padding(.vertical, 10).padding(.trailing, 10)
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            recorder.probeSettings = store.settings
            // Wait for the push animation to finish before touching the camera or audio, so opening a drill never stutters.
            try? await Task.sleep(nanoseconds: 450_000_000)
            recorder.claim(ownerID) { url in process(url, auto: true) }
            if let m = drill.metronome { metronome.configure(bpm: m.bpm, back: m.back, forward: m.forward); metronome.isOn = true }
        }
        .onChange(of: store.settings) { _, new in recorder.probeSettings = new }
        .onDisappear {
            recorder.release(ownerID)
            if drill.metronome != nil { metronome.isOn = false }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let movie = try? await item.loadTransferable(type: MovieFile.self) { process(movie.url, auto: false) }
                picked = nil
            }
        }
        .alert("Couldn't analyse that stroke", isPresented: $showError) { Button("OK") {} } message: { Text(errorText) }
        .sheet(isPresented: $showResult) {
            if let r = lastRecord {
                NavigationStack { ResultView(record: r, onClose: { showResult = false }).toolbar(.hidden, for: .navigationBar) }
                    .presentationBackground(Neu.base)
            }
        }
    }

    // MARK: Panel

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(drill.name).font(.rounded(22, .heavy))
                    NeuNote(drill.howTo)
                }

                NeuSegmented(selection: $infinite, options: [(false, "Challenge"), (true, "Infinite")])
                    .onChange(of: infinite) { _, _ in reset() }
                if infinite { NeuNote("Practise as long as you like. Nothing ends the session; your pass rate and best streak keep counting.") }

                progressCard

                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(text: drill.steps.count > 1 ? "Attempt \(min(attempt + 1, drill.maxAttempts)) target" : "Target")
                    Text(step.title).font(.rounded(16, .bold))
                    ForEach(Array(step.criteria.enumerated()), id: \.offset) { _, c in
                        HStack { Text(c.metric.name); Spacer(); Text(c.target).foregroundStyle(Neu.textSecondary) }.font(.rounded(12))
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).neuRaised(radius: 16, depth: 4)

                if !last.isEmpty { lastResultCard }

                if let onExit, attempt > 0 {
                    Button { onExit(passes, attempt, bestStreak) } label: {
                        Text("Finish and log").font(.rounded(15, .bold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }

                if finished {
                    banner("Drill complete", color: Neu.positive)
                    Button { reset() } label: { Text("Repeat drill").font(.rounded(15, .bold)).frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                } else if outOfAttempts {
                    banner("Out of attempts. Reset and try again.", color: .orange)
                    Button { reset() } label: { Text("Reset drill").font(.rounded(15, .bold)).frame(maxWidth: .infinity).padding(.vertical, 12) }
                        .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }

                MetronomeControls()
                    .padding(14).neuRaised(radius: 16, depth: 4)

                Button(role: .destructive) { reset() } label: {
                    Text(infinite ? "End & reset session" : "Reset drill").font(.rounded(13, .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.negative))
            }
            .padding(14)
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if infinite {
                let rate = history.isEmpty ? 0 : Int((Double(passes) / Double(history.count) * 100).rounded())
                HStack {
                    Text("Attempts \(history.count)").font(.rounded(15, .bold))
                    Spacer()
                    Text("Passed \(passes) (\(rate)%)").font(.rounded(13, .semibold)).foregroundStyle(rate >= 60 ? Neu.positive : .orange)
                }
                HStack {
                    Label("Streak \(streak)", systemImage: "flame.fill").foregroundStyle(streak > 0 ? .orange : Neu.textSecondary)
                    Spacer()
                    Label("Best \(bestStreak)", systemImage: "trophy.fill").foregroundStyle(.yellow)
                }.font(.rounded(12, .semibold))
                dots(history.suffix(20).map { Optional($0) })
            } else {
                HStack {
                    Text(drill.consecutive ? "Streak \(streak) / \(drill.passesNeeded)" : "Passed \(passes) / \(drill.passesNeeded)").font(.rounded(15, .bold))
                    Spacer()
                    Text("Attempt \(min(attempt, drill.maxAttempts)) / \(drill.maxAttempts)").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
                if drill.maxAttempts <= 30 {
                    dots((0..<drill.maxAttempts).map { $0 < history.count ? history[$0] : nil })
                } else {
                    dots(history.suffix(20).map { Optional($0) })   // long sessions: just the latest 20
                }
            }
        }
        .padding(14).neuInset(radius: 16)
    }

    private func dots(_ states: [Bool?]) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(states.enumerated()), id: \.offset) { _, ok in
                Circle().fill(ok.map { $0 ? Neu.positive : Neu.negative } ?? Color.white.opacity(0.12)).frame(width: 9, height: 9)
            }
        }
    }

    private var lastResultCard: some View {
        let ok = last.allSatisfy(\.passed)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(ok ? Neu.positive : Neu.negative)
                Text(ok ? "PASS" : "Not yet").font(.rounded(15, .heavy)).foregroundStyle(ok ? Neu.positive : Neu.negative)
                Spacer()
                if lastRecord != nil { Button("Open analysis") { showResult = true }.font(.rounded(12, .semibold)) }
            }
            ForEach(last) { r in
                HStack {
                    Image(systemName: r.passed ? "checkmark" : "xmark").foregroundStyle(r.passed ? Neu.positive : Neu.negative).frame(width: 14)
                    Text(r.criterion.metric.name)
                    Spacer()
                    Text(r.valueText).monospacedDigit().fontWeight(.semibold)
                }.font(.rounded(12))
                if !r.passed { Text("Target \(r.criterion.target)").font(.rounded(11)).foregroundStyle(Neu.textSecondary).padding(.leading, 22) }
            }
        }
        .padding(14).neuRaised(radius: 16, depth: 4)
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text).font(.rounded(15, .bold)).foregroundStyle(color)
            .frame(maxWidth: .infinity).padding(12).neuInset(radius: 14)
    }

    private func smallButton(_ icon: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46).neuGlass(Circle())
            Text(label).font(.rounded(10, .semibold))
        }.foregroundStyle(Neu.text)
    }

    private var recordButton: some View {
        ZStack {
            Circle().fill(Neu.base.opacity(0.82)).frame(width: 68, height: 68)
            Circle().strokeBorder(.white.opacity(0.85), lineWidth: 4).frame(width: 64, height: 64)
            if recorder.isRecording { RoundedRectangle(cornerRadius: 6).fill(Neu.negative).frame(width: 24, height: 24) }
            else { Circle().fill(Neu.negative).frame(width: 50, height: 50) }
        }
        .shadow(color: .black.opacity(0.45), radius: 8, x: 3, y: 3)
    }

    // MARK: Logic

    private func reset() {
        attempt = 0; passes = 0; streak = 0; bestStreak = 0; history = []; last = []; lastRecord = nil; finished = false
    }

    private func toggleRecording() async {
        if recorder.isRecording {
            if let url = await recorder.stopRecording() { process(url, auto: false) }
        } else { recorder.startRecording() }
    }

    private func process(_ url: URL, auto: Bool, settings: AppSettings? = nil) {
        guard !finished, !outOfAttempts else { try? FileManager.default.removeItem(at: url); return }
        analysis.submit(url: url, settings: settings ?? store.settings, auto: auto, tag: { metronome.tag(&$0) },
                        onResult: { metrics in
            var rec = StrokeRecord(videoFile: url.lastPathComponent, metrics: metrics)
            rec.drillID = drill.id
            strokes.add(rec)
            lastRecord = rec
            guard !finished, !outOfAttempts else { return }
            let results = drill.evaluate(metrics, attempt: attempt)
            last = results
            let ok = results.allSatisfy(\.passed)
            history.append(ok)
            if ok { Haptics.pass() } else { Haptics.miss() }
            attempt += 1
            if ok { passes += 1; streak += 1; bestStreak = max(bestStreak, streak) } else { streak = 0 }
            let done = !infinite && (drill.consecutive ? streak >= drill.passesNeeded : passes >= drill.passesNeeded)
            if done { finished = true; progress.complete(drill.id) }
        }, onFailure: { errorText = $0; showError = true })
    }

    private func runDemo() async {
        demoBusy = true; defer { demoBusy = false }
        let url = CameraRecorder.clipsDirectory.appendingPathComponent("demo-\(UUID().uuidString).mp4")
        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            var gen = SyntheticStroke()
            gen.faceImpact = Double.random(in: -2...2)
            gen.pathImpact = Double.random(in: -2...2)
            gen.impactOffset = Double.random(in: -6...6)
            gen.backTime = Double.random(in: 0.45...0.7)
            gen.backLength = Double.random(in: 90...150)
            return (try? await gen.makeVideo(at: url)) != nil
        }.value
        if ok { process(url, auto: false, settings: SyntheticStroke.demoSettings()) }
    }
}
