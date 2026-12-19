import SwiftUI
import SwiftData

/// Counts swings from live pose frames and scores each one against the drill's checks.
@Observable
final class LiveSwingSession {
    let drill: GolfDrill?
    let level: DrillLevel
    var view: CameraView
    let checks: [PoseCheck]
    /// Pose drills pass/fail each rep automatically; review drills and free swings just measure.
    let autoScore: Bool

    private(set) var reps: [RepResult] = []
    private(set) var latest: PoseFrame?
    private(set) var phase: SwingDetector.Phase = .noPose
    private(set) var fullBody = false
    @ObservationIgnored private var detector = SwingDetector()
    @ObservationIgnored private var lastSeen = Date.distantPast

    init(drill: GolfDrill?, level: DrillLevel, view: CameraView? = nil) {
        self.drill = drill
        self.level = level
        let cam = drill?.camera
        self.view = view ?? cam?.view ?? .faceOn
        self.checks = cam?.checks ?? []
        self.autoScore = cam?.mode == .pose
    }

    var made: Int { reps.filter { $0.passed == true }.count }
    var target: Int? { if case .rate(let n) = drill?.scoring(for: level) { return n }; return nil }
    /// What to show for each rep: the drill's checks, or every metric for this view.
    var shownMetrics: [PoseMetric] { checks.isEmpty ? PoseMetric.forView(view) : checks.map(\.metric) }

    func ingest(_ f: PoseFrame?) {
        latest = f
        if let f {
            lastSeen = .now
            fullBody = f.isFullBody
            for m in detector.ingest(f) {
                reps.append(RepResult.evaluate(m, number: reps.count + 1, checks: checks, autoScore: autoScore))
            }
        } else if Date.now.timeIntervalSince(lastSeen) > 0.6 {
            fullBody = false
        }
        phase = detector.phase
    }

    func undoLast() { if !reps.isEmpty { reps.removeLast() } }

    var message: (String, Color) {
        if latest == nil { return ("Step into the frame", .orange) }
        if !fullBody { return ("Step back: whole body in frame", .orange) }
        switch phase {
        case .noPose, .settling: return ("Get set at address and hold still", Neu.textSecondary)
        case .address: return ("Ready: swing when you like", Neu.accent)
        case .backswing, .downswing: return ("Swinging…", Neu.accent)
        case .finish: return ("Hold your finish", Neu.accent)
        }
    }

    func average(_ m: PoseMetric) -> Double? {
        let v = reps.compactMap { $0.metrics[m] }
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}

/// Full-screen live swing check: camera, skeleton, rep counter and per-rep feedback.
struct LiveSwingView: View {
    var drill: GolfDrill?
    var level: DrillLevel = .standard
    var onLogged: ((DrillLog) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var camera = SwingCamera(maxFPS: 60)
    @State private var session: LiveSwingSession
    @State private var started = false
    @State private var showSummary = false
    @State private var logging = false
    @State private var demo: Timer?
    @State private var savedClips = 0

    init(drill: GolfDrill?, level: DrillLevel = .standard, onLogged: ((DrillLog) -> Void)? = nil) {
        self.drill = drill
        self.level = level
        self.onLogged = onLogged
        _session = State(initialValue: LiveSwingSession(drill: drill, level: level))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.available { SwingPreview(layer: camera.previewLayer).ignoresSafeArea() }
            SkeletonOverlay(frame: session.latest, aspect: camera.available ? camera.aspect : 9.0 / 16.0).ignoresSafeArea()
            if !started { setupCard } else { overlay }
        }
        .statusBarHidden()
        .onAppear { OrientationLock.set(.portrait) }
        .task {
            camera.onPose = { [session] f in session.ingest(f) }
            await camera.start()
        }
        .onDisappear { camera.stop(); demo?.invalidate() }
        .sensoryFeedback(trigger: session.reps.count) { _, _ in
            guard let r = session.reps.last else { return nil }
            return r.passed == false ? .error : .success
        }
        .sheet(isPresented: $showSummary) { summary }
    }

    // MARK: Setup

    private var setupCard: some View {
        VStack {
            Spacer()
            NeuCard {
                Text(drill?.name ?? "Swing check").font(.rounded(22, .heavy))
                if drill == nil || drill?.camera?.view == nil {
                    NeuSegmented(selection: Binding(get: { session.view }, set: { session.view = $0 }),
                                 options: CameraView.allCases.map { ($0, $0.label) })
                }
                Label(session.view.label, systemImage: "iphone.gen3").font(.rounded(15, .bold)).foregroundStyle(Neu.accent)
                Text(session.view.setup).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                if !session.checks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.autoScore ? "A rep counts as made when:" : "Measured on each rep:").font(.rounded(12, .semibold))
                        ForEach(session.checks, id: \.self) { c in
                            Text("• \(c.metric.label) \(c.target)").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                        }
                    }
                }
                if !session.autoScore && drill != nil {
                    NeuNote("The camera counts your reps. You decide how many were good when you log.")
                }
                if !camera.available {
                    NeuNote(camera.status + " Run the demo to see how it works.")
                }
                HStack(spacing: 12) {
                    Button("Cancel") { dismiss() }.buttonStyle(NeuButtonStyle()).frame(maxWidth: 110)
                        .font(.rounded(15, .semibold)).padding(.vertical, 2)
                    Button { begin() } label: {
                        Text(camera.available ? "I'm set up" : "Run demo").font(.rounded(16, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }
            }
            .padding(16)
        }
    }

    private func begin() {
        started = true
        if !camera.available { startDemo() }
    }

    /// Simulator / no camera: plays synthetic swings, some with faults, through the same pipeline.
    private func startDemo() {
        var frames: [PoseFrame] = []
        var t = 0.0
        for i in 0..<6 {
            var s = DemoSwing(); s.downTheLine = session.view == .downTheLine
            s.weightShiftAtFinish = 0.4
            if i % 3 == 1 { s.headSwayAtImpact = 0.35; s.finishWobble = 0.08; s.earlyExtension = 0.15; s.spineLoss = 12 }
            if i % 3 == 2 { s.backswing = 0.6 }
            // Demo poses are centred on x = 0.5; move them to the middle of a portrait frame.
            let shift = 9.0 / 16.0 / 2 - 0.5
            let f = s.frames(startingAt: t).map { fr in
                PoseFrame(t: fr.t, joints: fr.joints.mapValues { CGPoint(x: $0.x + shift, y: $0.y) })
            }
            frames += f
            t = (f.last?.t ?? t) + 1 / 30
        }
        var i = 0
        demo = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { timer in
            guard i < frames.count else { timer.invalidate(); return }
            session.ingest(frames[i]); i += 1
        }
    }

    // MARK: Live overlay

    private var overlay: some View {
        VStack(spacing: 12) {
            HStack {
                Button { finish() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 42, height: 42) }
                    .neuGlass(Circle()).accessibilityLabel("Finish")
                Spacer()
                VStack(spacing: 2) {
                    Text(drill?.name ?? "Swing check").font(.rounded(15, .bold))
                    Text(session.view.label + (camera.formatText.isEmpty ? "" : " · " + camera.formatText))
                        .font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 6).neuGlass()
                Spacer()
                Button { toggleRecording() } label: {
                    Image(systemName: camera.isRecording ? "stop.fill" : "record.circle")
                        .font(.system(size: 18, weight: .bold)).foregroundStyle(camera.isRecording ? .red : Neu.text)
                        .frame(width: 42, height: 42)
                }
                .neuGlass(Circle()).disabled(!camera.available).opacity(camera.available ? 1 : 0.4)
                .accessibilityLabel(camera.isRecording ? "Stop recording" : "Record video")
            }
            let msg = session.message
            Text(msg.0).font(.rounded(14, .semibold)).foregroundStyle(msg.1)
                .padding(.horizontal, 14).padding(.vertical, 8).neuGlass()
            Spacer()
            if let r = session.reps.last { repCard(r) }
            counter
        }
        .padding(14)
        .foregroundStyle(Neu.text)
    }

    private var counter: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                if session.autoScore {
                    Text("\(session.made)/\(session.reps.count)").font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                    Text(session.target.map { "made · goal \($0) reps" } ?? "made").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                } else {
                    Text("\(session.reps.count)").font(.system(size: 40, weight: .heavy, design: .rounded).monospacedDigit())
                    Text(session.target.map { "reps of \($0)" } ?? "reps").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
            }
            .contentTransition(.numericText())
            Spacer()
            if !session.reps.isEmpty {
                Button { session.undoLast() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44) }
                    .neuGlass(Circle()).accessibilityLabel("Remove last rep")
            }
            Button { finish() } label: {
                Text("Finish").font(.rounded(16, .bold)).foregroundStyle(Neu.base).padding(.horizontal, 22).padding(.vertical, 13)
                    .background(Capsule().fill(Neu.accent))
            }
        }
        .padding(14).neuGlass(RoundedRectangle(cornerRadius: 22))
    }

    private func repCard(_ r: RepResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Rep \(r.number)").font(.rounded(13, .bold)).foregroundStyle(Neu.textSecondary)
                Spacer()
                if let p = r.passed {
                    Label(p ? "Made" : "Missed", systemImage: p ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.rounded(15, .heavy)).foregroundStyle(p ? Neu.positive : Neu.negative)
                }
            }
            ForEach(session.shownMetrics, id: \.self) { m in
                HStack {
                    Text(m.label).font(.rounded(13))
                    Spacer()
                    if let v = r.metrics[m] {
                        let check = session.checks.first { $0.metric == m }
                        Text(m.format(v)).font(.rounded(15, .bold).monospacedDigit())
                            .foregroundStyle(check.map { $0.passes(v) ? Neu.positive : Neu.negative } ?? Neu.text)
                        if let c = check { Text(c.target).font(.rounded(11)).foregroundStyle(Neu.textSecondary).frame(width: 64, alignment: .trailing) }
                    } else {
                        Text("—").foregroundStyle(Neu.textSecondary)
                    }
                }
            }
        }
        .padding(14).neuGlass(RoundedRectangle(cornerRadius: 18))
        .id(r.id)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Recording

    private func toggleRecording() {
        if camera.isRecording {
            let swingsSoFar = session.reps.map(\.metrics)
            camera.stopRecording { url in
                guard let url else { return }
                saveClip(url, swings: swingsSoFar)
            }
        } else {
            camera.startRecording()
        }
    }

    private func saveClip(_ url: URL, swings: [SwingMetrics]) {
        let clip = SwingClip(fileName: url.lastPathComponent, drillID: drill?.id, view: session.view, fps: camera.fps)
        Task {
            clip.duration = await ClipLibrary.duration(of: url)
            ctx.insert(clip)
            try? ctx.save()
            savedClips += 1
        }
    }

    private func finish() {
        demo?.invalidate()
        if camera.isRecording { toggleRecording() }
        if session.reps.isEmpty { dismiss() } else { showSummary = true }
    }

    // MARK: Summary

    private var summary: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        if session.autoScore {
                            StatTile(title: "Made", value: "\(session.made)/\(session.reps.count)", color: Neu.accent)
                        }
                        StatTile(title: "Reps", value: "\(session.reps.count)")
                        if savedClips > 0 { StatTile(title: "Clips saved", value: "\(savedClips)") }
                    }
                    NeuCard {
                        SectionTitle(text: "Averages")
                        ForEach(session.shownMetrics, id: \.self) { m in
                            HStack {
                                Text(m.label).font(.rounded(14))
                                Spacer()
                                Text(session.average(m).map(m.format) ?? "—").font(.rounded(15, .bold).monospacedDigit())
                            }
                        }
                        NeuNote(session.shownMetrics.map { "\($0.label): \($0.explanation)" }.joined(separator: "\n"))
                    }
                    NeuCard {
                        SectionTitle(text: "Each rep")
                        ForEach(session.reps) { r in
                            HStack {
                                Text("\(r.number)").font(.rounded(13, .bold)).frame(width: 24)
                                if let p = r.passed {
                                    Image(systemName: p ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(p ? Neu.positive : Neu.negative)
                                }
                                Spacer()
                                Text(session.shownMetrics.prefix(3).compactMap { m in r.metrics[m].map(m.format) }.joined(separator: " · "))
                                    .font(.rounded(12).monospacedDigit()).foregroundStyle(Neu.textSecondary)
                            }
                        }
                    }
                    if drill != nil {
                        Button { logging = true } label: {
                            Label("Log this session", systemImage: "square.and.pencil").font(.rounded(17, .bold))
                                .frame(maxWidth: .infinity).padding(.vertical, 15)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                    }
                    Button { showSummary = false; dismiss() } label: {
                        Text(drill == nil ? "Done" : "Close without logging").font(.rounded(15, .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(NeuButtonStyle())
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Session summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Back to camera") { showSummary = false } } }
            .sheet(isPresented: $logging) {
                if let d = drill {
                    LogDrillSheet(drill: d, level: level,
                                  prefill: DrillResultPrefill(made: session.autoScore ? session.made : nil,
                                                              attempts: session.reps.count,
                                                              notes: "Camera: \(session.reps.count) reps" + (session.autoScore ? ", \(session.made) passed checks" : "")),
                                  onSaved: { log in
                                      onLogged?(log)
                                      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showSummary = false; dismiss() }
                                  })
                }
            }
        }
        .presentationBackground(Neu.base)
    }
}
