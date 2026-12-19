import SwiftUI
import SwiftData

/// A plan ready to run, plus where it came from.
struct RunnablePlan: Identifiable, Hashable {
    var id = UUID()
    var plan: PracticePlan
    var programID: String? = nil
    var programSessionKey: String? = nil
}

/// Pure state of a running session, so it can be unit tested without a UI.
struct SessionRunState {
    enum BlockStatus: Equatable { case pending, done, skipped }

    let blocks: [PlanBlock]
    private(set) var index = 0
    private(set) var status: [BlockStatus]
    private(set) var loggedDrills: Set<Int> = []
    /// Seconds spent on each block (the timer only counts while running).
    private(set) var elapsed: [TimeInterval]
    /// Extra seconds added to each block's countdown with "+1 min".
    private(set) var extra: [TimeInterval]
    private(set) var runningSince: Date?
    private(set) var finished = false

    init(blocks: [PlanBlock]) {
        self.blocks = blocks
        status = Array(repeating: .pending, count: blocks.count)
        elapsed = Array(repeating: 0, count: blocks.count)
        extra = Array(repeating: 0, count: blocks.count)
        finished = blocks.isEmpty
    }

    var current: PlanBlock? { blocks.indices.contains(index) && !finished ? blocks[index] : nil }
    var isRunning: Bool { runningSince != nil }
    var completedCount: Int { status.filter { $0 == .done }.count }

    func elapsed(at now: Date) -> TimeInterval {
        guard blocks.indices.contains(index) else { return 0 }
        return elapsed[index] + (runningSince.map { now.timeIntervalSince($0) } ?? 0)
    }
    func remaining(at now: Date) -> TimeInterval {
        guard let b = current else { return 0 }
        return TimeInterval(b.minutes * 60) + extra[index] - elapsed(at: now)
    }
    func totalMinutes(at now: Date) -> Int {
        var e = elapsed
        if let s = runningSince, e.indices.contains(index) { e[index] += now.timeIntervalSince(s) }
        return Int((e.reduce(0, +) / 60).rounded())
    }

    mutating func start(_ now: Date) { if runningSince == nil && !finished { runningSince = now } }
    mutating func pause(_ now: Date) {
        if let s = runningSince { elapsed[index] += now.timeIntervalSince(s); runningSince = nil }
    }
    mutating func toggle(_ now: Date) { isRunning ? pause(now) : start(now) }
    mutating func addMinute() {
        guard blocks.indices.contains(index) else { return }
        extra[index] += 60
    }
    mutating func markLogged() {
        guard !finished else { return }
        loggedDrills.insert(index)
    }

    /// Finish the current block as done and move on.
    mutating func complete(_ now: Date) { advance(.done, now) }
    mutating func skip(_ now: Date) { advance(.skipped, now) }
    mutating func back(_ now: Date) {
        guard index > 0 else { return }
        pause(now); finished = false
        index -= 1
        status[index] = .pending
    }
    mutating func finishEarly(_ now: Date) {
        pause(now); finished = true
    }

    private mutating func advance(_ s: BlockStatus, _ now: Date) {
        guard !finished, blocks.indices.contains(index) else { return }
        let wasRunning = isRunning
        pause(now)
        status[index] = s
        if index + 1 < blocks.count {
            index += 1
            if wasRunning { start(now) }
        } else {
            finished = true
        }
    }

    var drillIDsDone: [String] { blocks.indices.filter { status[$0] == .done }.map { blocks[$0].drill } }
}

// MARK: - View

struct SessionRunnerView: View {
    let run: RunnablePlan
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Environment(DrillStore.self) private var store
    @Query private var enrollments: [ProgramEnrollment]

    @State private var state: SessionRunState
    @State private var logging = false
    @State private var camera: CameraAction?
    @State private var confirmQuit = false
    @State private var showSteps = false
    @State private var notes = ""
    @State private var timeUp = false

    init(run: RunnablePlan) {
        self.run = run
        _state = State(initialValue: SessionRunState(blocks: run.plan.blocks))
    }

    var body: some View {
        NavigationStack {
            Group {
                if state.finished { summary } else if let b = state.current, let d = store.drill(id: b.drill) { blockView(b, d) }
            }
            .neuScreen()
            .navigationTitle(run.plan.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(state.finished ? "Discard" : "End") {
                        if state.finished || state.completedCount == 0 && state.totalMinutes(at: .now) == 0 { dismiss() } else { confirmQuit = true }
                    }
                }
            }
            .confirmationDialog("End this session?", isPresented: $confirmQuit, titleVisibility: .visible) {
                Button("Finish and save") { state.finishEarly(.now) }
                Button("Discard session", role: .destructive) { dismiss() }
                Button("Keep practicing", role: .cancel) {}
            } message: { Text("Drill results you logged are kept either way.") }
        }
        .sensoryFeedback(.success, trigger: timeUp)
        .sheet(isPresented: $logging) {
            if let b = state.current, let d = store.drill(id: b.drill) {
                LogDrillSheet(drill: d, level: b.level, onSaved: { _ in state.markLogged() })
            }
        }
        .fullScreenCover(item: $camera) { a in
            CameraActionHost(action: a, onLogged: { _ in state.markLogged() })
        }
    }

    // MARK: Block

    private func blockView(_ b: PlanBlock, _ d: GolfDrill) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                progressBar
                VStack(alignment: .leading, spacing: 6) {
                    Text("Drill \(state.index + 1) of \(state.blocks.count) · \(b.level.label)")
                        .font(.rounded(12, .bold)).foregroundStyle(Neu.accent)
                    Text(d.name).font(.rounded(26, .heavy))
                    if let note = b.note { Text(note).font(.rounded(14)).foregroundStyle(Neu.textSecondary) }
                }

                timerCard(b)

                NeuCard {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "flag.checkered").foregroundStyle(Neu.accent).padding(.top, 2)
                        Text(d.goal(for: b.level)).font(.rounded(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    }
                    if let p = d.progression(b.level), b.level != .standard {
                        Text(p.change).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    DrillDiagramView(diagram: d.diagram)
                        .aspectRatio(1.45, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(5).neuInset(radius: 18)
                    DisclosureGroup(isExpanded: $showSteps) {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(d.steps.enumerated()), id: \.offset) { i, s in
                                Text("\(i + 1). \(s)").font(.rounded(13)).fixedSize(horizontal: false, vertical: true)
                            }
                            Text("Feel: " + d.feel).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 8)
                    } label: {
                        Text("How to do it").font(.rounded(14, .semibold)).foregroundStyle(Neu.text)
                    }
                    .tint(Neu.accent)
                    NavigationLink { GolfDrillDetailView(drill: d, level: b.level) } label: {
                        Text("Full drill page").font(.rounded(13, .semibold)).foregroundStyle(Neu.accent)
                    }
                }

                HStack(spacing: 12) {
                    Button { logging = true } label: {
                        Label(state.loggedDrills.contains(state.index) ? "Logged" : "Log result",
                              systemImage: state.loggedDrills.contains(state.index) ? "checkmark.circle.fill" : "square.and.pencil")
                            .font(.rounded(15, .bold)).frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(NeuButtonStyle(tint: state.loggedDrills.contains(state.index) ? Neu.positive : Neu.text))
                    if let cam = d.camera {
                        Button { camera = cam.mode == .putting ? .putting(d, b.level) : .live(d, b.level) } label: {
                            Label("Camera", systemImage: "camera.fill").font(.rounded(15, .bold))
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                    }
                }

                HStack(spacing: 12) {
                    Button { state.back(.now) } label: {
                        Image(systemName: "chevron.left").font(.system(size: 16, weight: .bold)).frame(width: 52).padding(.vertical, 15)
                    }
                    .buttonStyle(NeuButtonStyle())
                    .disabled(state.index == 0).opacity(state.index == 0 ? 0.4 : 1)
                    .accessibilityLabel("Previous drill")
                    Button { state.skip(.now) } label: {
                        Text("Skip").font(.rounded(15, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.textSecondary))
                    Button { state.complete(.now) } label: {
                        Text(state.index + 1 == state.blocks.count ? "Finish" : "Done, next").font(.rounded(16, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }
            }
            .padding(20)
        }
    }

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(state.blocks.indices, id: \.self) { i in
                Capsule()
                    .fill(i == state.index ? Neu.accent : (state.status[i] == .done ? Neu.accent.opacity(0.55) : (state.status[i] == .skipped ? Neu.textSecondary.opacity(0.35) : Neu.baseDeep)))
                    .frame(height: 6)
            }
        }
        .accessibilityElement().accessibilityLabel("Drill \(state.index + 1) of \(state.blocks.count)")
    }

    private func timerCard(_ b: PlanBlock) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let rem = state.remaining(at: ctx.date)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rem >= 0 ? "Time left" : "Over time").font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)
                    Text(Self.clock(abs(rem))).font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(rem >= 0 ? Neu.text : .orange)
                        .contentTransition(.numericText())
                }
                Spacer()
                Button { state.addMinute() } label: {
                    Text("+1").font(.rounded(15, .bold)).frame(width: 48, height: 48)
                }
                .buttonStyle(NeuButtonStyle(radius: 24)).accessibilityLabel("Add a minute")
                Button { state.toggle(.now) } label: {
                    Image(systemName: state.isRunning ? "pause.fill" : "play.fill").font(.system(size: 22, weight: .bold))
                        .frame(width: 64, height: 64)
                }
                .buttonStyle(NeuButtonStyle(radius: 32, tint: Neu.accent))
                .accessibilityLabel(state.isRunning ? "Pause timer" : "Start timer")
            }
            .padding(16).neuRaised(radius: 22)
            .onChange(of: rem <= 0) { _, over in if over && state.isRunning { timeUp.toggle() } }
        }
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Summary

    private var summary: some View {
        let mins = max(1, state.totalMinutes(at: .now))
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 54)).foregroundStyle(Neu.accent)
                    Text("Session complete").font(.rounded(26, .heavy))
                    Text(run.plan.name).font(.rounded(15)).foregroundStyle(Neu.textSecondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10)

                HStack(spacing: 10) {
                    StatTile(title: "Drills done", value: "\(state.completedCount)/\(state.blocks.count)")
                    StatTile(title: "Minutes", value: "\(mins)")
                    StatTile(title: "Logged", value: "\(state.loggedDrills.count)")
                }

                NeuCard {
                    SectionTitle(text: "Drills")
                    ForEach(state.blocks.indices, id: \.self) { i in
                        HStack {
                            Image(systemName: state.status[i] == .done ? "checkmark.circle.fill" : (state.status[i] == .skipped ? "forward.fill" : "circle"))
                                .foregroundStyle(state.status[i] == .done ? Neu.positive : Neu.textSecondary)
                            Text(store.drill(id: state.blocks[i].drill)?.name ?? state.blocks[i].drill).font(.rounded(14))
                            Spacer()
                            if state.loggedDrills.contains(i) { Image(systemName: "square.and.pencil").font(.system(size: 11)).foregroundStyle(Neu.accent) }
                        }
                    }
                }

                NeuCard {
                    SectionTitle(text: "Notes")
                    TextField("How did it go?", text: $notes, axis: .vertical).font(.rounded(15)).lineLimit(3...6)
                        .padding(12).neuInset(radius: 12)
                }

                Button { save(minutes: mins) } label: {
                    Text("Save session").font(.rounded(17, .bold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                }
                .buttonStyle(NeuButtonStyle(tint: Neu.accent))
            }
            .padding(20)
        }
    }

    private func save(minutes: Int) {
        let s = PracticeSession(planName: run.plan.name, planID: run.plan.id, programID: run.programID,
                                programSessionKey: run.programSessionKey, minutes: minutes,
                                blocksCompleted: state.completedCount, blocksTotal: state.blocks.count,
                                drillIDs: state.drillIDsDone, notes: notes.trimmingCharacters(in: .whitespacesAndNewlines))
        ctx.insert(s)
        if let pid = run.programID, let key = run.programSessionKey,
           let e = enrollments.first(where: { $0.programID == pid && $0.active }), !e.completedKeys.contains(key) {
            e.completedKeys.append(key)
        }
        try? ctx.save()
        dismiss()
    }
}
