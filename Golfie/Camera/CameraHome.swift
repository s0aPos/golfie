import SwiftUI
import SwiftData

// MARK: - Library putting drills scored by the Putting Lab

extension Drill {
    /// A Putting Lab drill built from a library drill's camera checks, sized for the chosen level.
    init?(library d: GolfDrill, level: DrillLevel) {
        guard let checks = d.camera?.putting, !checks.isEmpty else { return nil }
        let criteria: [Criterion] = checks.compactMap { c in
            guard let m = DrillMetric(rawValue: c.metric) else { return nil }
            let rule: Criterion.Rule
            if let w = c.within { rule = .within(w) }
            else if let lo = c.min, let hi = c.max { rule = .between(lo, hi) }
            else if let lo = c.min { rule = .atLeast(lo) }
            else if let hi = c.max { rule = .atMost(hi) }
            else { return nil }
            return Criterion(metric: m, rule: rule, requiresBall: c.requiresBall ?? false)
        }
        guard !criteria.isEmpty else { return nil }
        let category: DrillCategory = criteria.contains { $0.metric == .tempo } ? .tempo : (criteria.contains { $0.metric == .path } ? .path : .face)
        let step = DrillStep(title: d.goal(for: level), criteria: criteria)
        switch d.scoring(for: level) {
        case .rate(let n):
            // Every attempt counts; the session ends after n putts.
            self.init(id: "lib-\(d.id)", name: d.name, category: category, level: d.level, blurb: d.summary,
                      howTo: d.steps.joined(separator: " "), steps: [step], passesNeeded: n, maxAttempts: n)
        default:
            // "In a row" drills: the streak target is the number in the level's goal ("20 through in a row").
            // The best streak is what gets logged, so running out of attempts still records progress.
            let target = Self.firstNumber(in: d.goal(for: level)) ?? 10
            self.init(id: "lib-\(d.id)", name: d.name, category: category, level: d.level, blurb: d.summary,
                      howTo: d.steps.joined(separator: " "), steps: [step], passesNeeded: target,
                      maxAttempts: min(100, max(target * 3, 20)), consecutive: true)
        }
    }

    static func firstNumber(in text: String) -> Int? {
        guard let r = text.range(of: #"\d+"#, options: .regularExpression) else { return nil }
        return Int(text[r])
    }
}

/// Runs a library putting drill in the Putting Lab (landscape), then logs the result to Golfie.
struct LibraryPuttingHost: View {
    let drill: GolfDrill
    let level: DrillLevel
    var onLogged: ((DrillLog) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var settings = SettingsStore()
    @State private var strokes = StrokeStore()
    @State private var drillProgress = DrillProgress()
    @State private var recorder = CameraRecorder()
    @State private var analysis = AnalysisService()
    @State private var metronome = Metronome()
    @State private var result: DrillResultPrefill?

    var body: some View {
        Group {
            if let pd = Drill(library: drill, level: level) {
                DrillSessionView(drill: pd) { passes, attempts, best in
                    guard attempts > 0 else { close(); return }
                    switch drill.scoring(for: level) {
                    case .rate: result = DrillResultPrefill(made: passes, attempts: attempts, notes: "Putting Lab: \(passes)/\(attempts) passed")
                    case .score: result = DrillResultPrefill(score: Double(best), notes: "Putting Lab: best streak \(best) (\(passes)/\(attempts) passed)")
                    case .done: result = DrillResultPrefill(notes: "Putting Lab: \(passes)/\(attempts) passed")
                    }
                }
            } else {
                Text("This drill has no Putting Lab checks.").onTapGesture { close() }
            }
        }
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .environment(settings).environment(recorder).environment(strokes)
        .environment(analysis).environment(metronome).environment(drillProgress)
        .tint(Neu.accent)
        .onAppear { OrientationLock.set(.landscape) }
        .sheet(item: Binding(get: { result.map { PrefillBox(p: $0) } }, set: { if $0 == nil { result = nil } })) { box in
            LogDrillSheet(drill: drill, level: level, prefill: box.p, onSaved: { log in
                onLogged?(log)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { close() }
            })
        }
    }

    private func close() {
        metronome.isOn = false
        recorder.stopSession()
        OrientationLock.set(.portrait)
        dismiss()
    }
}

private struct PrefillBox: Identifiable { let id = UUID(); let p: DrillResultPrefill }

// MARK: - Routing camera actions

struct CameraActionHost: View {
    let action: CameraAction
    var onLogged: ((DrillLog) -> Void)? = nil

    var body: some View {
        switch action {
        case .live(let d, let l): LiveSwingView(drill: d, level: l, onLogged: onLogged)
        case .record(let d): RecordSwingView(drill: d)
        case .putting(let d, let l): LibraryPuttingHost(drill: d, level: l, onLogged: onLogged)
        }
    }
}

// MARK: - Camera tab

struct CameraHomeView: View {
    @Environment(DrillStore.self) private var store
    @Query(sort: \SwingClip.date, order: .reverse) private var clips: [SwingClip]
    @State private var action: CameraAction?
    @State private var freeCheck = false
    @State private var showPutting = false
    @State private var playing: SwingClip?

    private var cameraDrills: [GolfDrill] { store.drills.filter { $0.camera != nil } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    bigCard("Swing check", "figure.golf",
                            "Live body tracking from a tripod. Counts every swing and measures head sway, hip slide, weight shift, balance, tempo and early extension.") {
                        freeCheck = true
                    }
                    bigCard("Record & review", "video.fill",
                            "Record in slow motion, step frame by frame, draw lines and angles, and compare two swings side by side.") {
                        action = .record(nil)
                    }
                    bigCard("Putting Lab", "circle.dotted.and.circle",
                            "Stroke analysis on a putting mat: face, path, strike and tempo, with 28 pass/fail drills.") {
                        showPutting = true
                    }

                    HStack {
                        SectionTitle(text: "Your clips")
                        Spacer()
                        NavigationLink { ClipsListView() } label: { Text(clips.isEmpty ? "Import" : "See all").font(.rounded(13, .semibold)).foregroundStyle(Neu.accent) }
                    }
                    if clips.isEmpty {
                        NeuNote("Clips you record or import show up here.")
                    } else {
                        ForEach(clips.prefix(3)) { c in
                            Button { playing = c } label: { ClipRow(clip: c) }.buttonStyle(.plain)
                        }
                    }

                    SectionTitle(text: "Drills the camera can score")
                    ForEach([DrillCamera.Mode.pose, .putting, .review], id: \.self) { mode in
                        let ds = cameraDrills.filter { $0.camera?.mode == mode }
                        if !ds.isEmpty {
                            Text(modeTitle(mode)).font(.rounded(13, .bold)).foregroundStyle(Neu.accent).padding(.top, 4)
                            ForEach(ds) { d in
                                NavigationLink { GolfDrillDetailView(drill: d) } label: { cameraDrillRow(d) }.buttonStyle(.plain)
                            }
                        }
                    }

                    NeuNote("Filming tip: use a tripod at hip height, 3–4 m away, with your whole body and club in frame. Face-on for sway, balance and tempo; down-the-line for posture and early extension.")
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item: $action) { CameraActionHost(action: $0) }
            .fullScreenCover(isPresented: $freeCheck) { LiveSwingView(drill: nil) }
            .fullScreenCover(isPresented: $showPutting) { PuttingRootView { showPutting = false } }
            .fullScreenCover(item: $playing) { ClipPlayerView(clip: $0) }
        }
    }

    private func modeTitle(_ m: DrillCamera.Mode) -> String {
        switch m {
        case .pose: "Scored automatically"
        case .putting: "Scored by the Putting Lab"
        case .review: "Reps counted, you judge"
        }
    }

    private func bigCard(_ title: String, _ icon: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(Neu.accent)
                    .frame(width: 50, height: 50).neuInset(radius: 15)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.rounded(17, .bold)).foregroundStyle(Neu.text)
                    Text(text).font(.rounded(12)).foregroundStyle(Neu.textSecondary).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14).neuRaised(radius: 20, depth: 5)
        }
        .buttonStyle(.plain)
    }

    private func cameraDrillRow(_ d: GolfDrill) -> some View {
        HStack(spacing: 12) {
            DrillThumb(drill: d)
            VStack(alignment: .leading, spacing: 3) {
                Text(d.name).font(.rounded(14, .bold)).foregroundStyle(Neu.text)
                Text(d.camera?.view?.label ?? "Putting mat").font(.rounded(11)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(10).neuRaised(radius: 14, depth: 3)
    }
}
