import SwiftUI
import SwiftData
import Charts

// MARK: - Today

struct TodayView: View {
    @Binding var tab: AppTab
    var startPlan: (RunnablePlan) -> Void
    @Binding var showStart: Bool

    @Environment(DrillStore.self) private var store
    @Query(sort: \DrillLog.date, order: .reverse) private var logs: [DrillLog]
    @Query(sort: \PracticeSession.date, order: .reverse) private var sessions: [PracticeSession]
    @Query private var enrollments: [ProgramEnrollment]
    @Query(sort: \SwingClip.date, order: .reverse) private var clips: [SwingClip]
    @AppStorage(SavedDrills.key) private var savedRaw = ""
    @AppStorage("drills.section") private var drillsSection = "Library"
    @State private var showSettings = false
    @State private var playing: SwingClip?

    private var stats: PracticeStats { PracticeStats.make(logs, sessions) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    programOrSuggestion
                    weekCard
                    levelUps
                    HStack(spacing: 12) {
                        shortcut("Fix a fault", "stethoscope") { drillsSection = "Fault finder"; tab = .drills }
                        shortcut("Swing check", "figure.golf") { tab = .camera }
                    }
                    savedDrills
                    recentClips
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView().presentationBackground(Neu.base) }
            .fullScreenCover(item: $playing) { ClipPlayerView(clip: $0) }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month().day())).font(.rounded(13, .semibold)).foregroundStyle(Neu.textSecondary)
                Text(greeting).font(.rounded(28, .heavy))
            }
            Spacer()
            if stats.dayStreak > 0 {
                Label("\(stats.dayStreak)", systemImage: "flame.fill").font(.rounded(17, .heavy)).foregroundStyle(.orange)
                    .padding(.horizontal, 12).padding(.vertical, 8).neuRaised(radius: 14, depth: 3)
                    .accessibilityLabel("\(stats.dayStreak)-day streak")
            }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: .now)
        return h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
    }

    @ViewBuilder private var programOrSuggestion: some View {
        if let e = enrollments.first(where: { $0.active }), let p = store.program(id: e.programID) {
            NeuCard {
                HStack {
                    SectionTitle(text: p.name)
                    Spacer()
                    Text("\(Int((e.progress(in: p) * 100).rounded()))%").font(.rounded(13, .bold)).foregroundStyle(Neu.accent)
                }
                ProgressView(value: e.progress(in: p)).tint(Neu.accent)
                if let n = e.next(in: p), let plan = store.plan(id: n.planID) {
                    Text("Week \(n.week + 1) · \(p.weeks[n.week].focus)").font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)
                    Text(plan.name).font(.rounded(20, .bold))
                    Text("\(drillCount(plan.blocks.count)) · \(plan.minutes) min · \(plan.place)").font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                    startButton { startPlan(RunnablePlan(plan: plan, programID: p.id, programSessionKey: ProgramEnrollment.key(week: n.week, session: n.session))) }
                } else {
                    Label("Program complete. Pick your next one.", systemImage: "trophy.fill").font(.rounded(15, .bold)).foregroundStyle(.yellow)
                }
                NavigationLink { ProgramDetailView(program: p, startPlan: startPlan) } label: {
                    Text("See program").font(.rounded(13, .semibold)).foregroundStyle(Neu.accent)
                }
            }
        } else if let plan = PracticeCoach.suggestedPlan(store: store, logs: logs) {
            NeuCard {
                SectionTitle(text: "Suggested session")
                Text(plan.name).font(.rounded(20, .bold))
                Text(plan.summary).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                Text("\(drillCount(plan.blocks.count)) · \(plan.minutes) min · picked from what you've practiced least lately")
                    .font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                startButton { startPlan(RunnablePlan(plan: plan)) }
                HStack {
                    Button("Other sessions") { showStart = true }
                    Spacer()
                    Button("Start a program") { drillsSection = "Plans"; tab = .drills }
                }
                .font(.rounded(13, .semibold)).foregroundStyle(Neu.accent)
            }
        }
    }

    private func startButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Start session", systemImage: "play.fill").font(.rounded(16, .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
        }
        .buttonStyle(NeuButtonStyle(tint: Neu.accent))
    }

    private var weekCard: some View {
        NeuCard(padding: 14) {
            SectionTitle(text: "Last 7 days")
            HStack(spacing: 0) {
                ForEach((0..<7).reversed(), id: \.self) { back in
                    let day = Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now))!
                    let on = stats.practiceDays.contains(day)
                    VStack(spacing: 6) {
                        Circle().fill(on ? Neu.accent : Neu.baseDeep).frame(width: 26, height: 26)
                            .overlay(on ? Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Neu.base) : nil)
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.rounded(11, .semibold)).foregroundStyle(back == 0 ? Neu.text : Neu.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 10) {
                StatTile(title: "Minutes", value: "\(stats.minutesThisWeek)")
                StatTile(title: "Drills logged", value: "\(logs.filter { $0.date > .now.addingTimeInterval(-7 * 86400) }.count)")
            }
        }
    }

    @ViewBuilder private var levelUps: some View {
        let ready = Array(Set(logs.prefix(40).map(\.drillID))).compactMap { id -> (GolfDrill, DrillLevel)? in
            guard let d = store.drill(id: id), let l = PracticeCoach.readyToLevelUp(d, logs: logs) else { return nil }
            return (d, l)
        }.sorted { $0.0.name < $1.0.name }
        if !ready.isEmpty {
            NeuCard(padding: 14) {
                Label("Ready to level up", systemImage: "arrow.up.circle.fill").font(.rounded(15, .bold)).foregroundStyle(Neu.accent)
                ForEach(ready.prefix(3), id: \.0.id) { d, l in
                    NavigationLink { GolfDrillDetailView(drill: d, level: l) } label: {
                        HStack {
                            Text(d.name).font(.rounded(14, .semibold)).foregroundStyle(Neu.text)
                            Spacer()
                            Text("Try \(l.label)").font(.rounded(12, .bold)).foregroundStyle(Neu.accent)
                        }
                        .padding(10).neuInset(radius: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func shortcut(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Neu.accent)
                Text(title).font(.rounded(14, .bold)).foregroundStyle(Neu.text)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16).neuRaised(radius: 18, depth: 5)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var savedDrills: some View {
        let saved = SavedDrills.ids(savedRaw).compactMap { store.drill(id: $0) }.sorted { $0.name < $1.name }
        if !saved.isEmpty {
            SectionTitle(text: "Saved drills")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(saved) { d in
                        NavigationLink { GolfDrillDetailView(drill: d) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                DrillThumb(drill: d, width: 120)
                                Text(d.name).font(.rounded(13, .bold)).foregroundStyle(Neu.text).lineLimit(1)
                                Text("\(d.minutes) min").font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                            }
                            .frame(width: 120).padding(10).neuRaised(radius: 16, depth: 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
            }
            .padding(.horizontal, -6)
        }
    }

    @ViewBuilder private var recentClips: some View {
        if !clips.isEmpty {
            SectionTitle(text: "Recent clips")
            ForEach(clips.prefix(2)) { c in Button { playing = c } label: { ClipRow(clip: c) }.buttonStyle(.plain) }
        }
    }
}

// MARK: - Progress

struct ProgressTabView: View {
    @Environment(DrillStore.self) private var store
    @Query(sort: \DrillLog.date, order: .reverse) private var logs: [DrillLog]
    @Query(sort: \PracticeSession.date, order: .reverse) private var sessions: [PracticeSession]
    @Query private var enrollments: [ProgramEnrollment]
    @State private var showSettings = false

    private var stats: PracticeStats { PracticeStats.make(logs, sessions) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if logs.isEmpty && sessions.isEmpty {
                        NeuCard {
                            Text("No practice yet").font(.rounded(18, .bold))
                            NeuNote("Run a session or log a drill and your progress shows up here. To look around first, load demo history in Settings.")
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        StatTile(title: "This week", value: "\(stats.minutesThisWeek) min")
                        StatTile(title: "Streak", value: "\(stats.dayStreak) day\(stats.dayStreak == 1 ? "" : "s")", color: stats.dayStreak > 0 ? .orange : Neu.text)
                        StatTile(title: "Total practice", value: hours(stats.totalMinutes))
                        StatTile(title: "Drill sessions", value: "\(logs.count)")
                    }
                    weeklyChart
                    calendar
                    programs
                    drillsCard
                    faultsCard
                    sessionsCard
                    NavigationLink { DispersionView() } label: {
                        NavCard(icon: "scope", title: "Sim data", detail: "Import launch monitor CSVs and see your dispersion by club.")
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView().presentationBackground(Neu.base) }
        }
    }

    private func hours(_ m: Int) -> String { m < 60 ? "\(m) min" : String(format: "%.1f h", Double(m) / 60) }

    private var weeklyChart: some View {
        NeuCard {
            SectionTitle(text: "Minutes per week")
            Chart(stats.weekly) { w in
                BarMark(x: .value("Week", w.start, unit: .weekOfYear), y: .value("Minutes", w.minutes))
                    .foregroundStyle(Neu.accent.gradient).cornerRadius(5)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Neu.textSecondary)
                }
            }
            .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
            .frame(height: 150)
        }
    }

    private var calendar: some View {
        NeuCard(padding: 14) {
            SectionTitle(text: "Last 5 weeks")
            let cal = Calendar.current
            let today = cal.startOfDay(for: .now)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach((0..<35).reversed(), id: \.self) { back in
                    let day = cal.date(byAdding: .day, value: -back, to: today)!
                    RoundedRectangle(cornerRadius: 5)
                        .fill(stats.practiceDays.contains(day) ? Neu.accent : Neu.baseDeep)
                        .frame(height: 24)
                        .overlay(back == 0 ? RoundedRectangle(cornerRadius: 5).stroke(Neu.text.opacity(0.6), lineWidth: 1) : nil)
                }
            }
            .accessibilityLabel("\(stats.practiceDays.filter { $0 > today.addingTimeInterval(-35 * 86400) }.count) practice days in the last 5 weeks")
        }
    }

    @ViewBuilder private var programs: some View {
        let mine = enrollments.compactMap { e in store.program(id: e.programID).map { (e, $0) } }
        if !mine.isEmpty {
            NeuCard {
                SectionTitle(text: "Programs")
                ForEach(mine, id: \.0.persistentModelID) { e, p in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(p.name).font(.rounded(15, .bold))
                            Spacer()
                            Text(e.active ? "\(e.completedKeys.count)/\(p.sessionCount)" : "Left").font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)
                        }
                        ProgressView(value: e.progress(in: p)).tint(e.active ? Neu.accent : Neu.textSecondary)
                    }
                }
            }
        }
    }

    @ViewBuilder private var drillsCard: some View {
        let ids = logs.reduce(into: [String]()) { if !$0.contains($1.drillID) { $0.append($1.drillID) } }
        if !ids.isEmpty {
            NeuCard {
                SectionTitle(text: "Your drills")
                ForEach(ids.prefix(12), id: \.self) { id in
                    if let d = store.drill(id: id) {
                        let mine = logs.filter { $0.drillID == id }
                        let summary = DrillProgressSummary.make(mine, scoring: d.scoring)
                        NavigationLink { GolfDrillDetailView(drill: d) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.name).font(.rounded(14, .bold)).foregroundStyle(Neu.text)
                                    Text("\(summary.sessions) session\(summary.sessions == 1 ? "" : "s") · last \(summary.last?.date.formatted(.relative(presentation: .named)) ?? "—")")
                                        .font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                                }
                                Spacer()
                                if let b = summary.best {
                                    Text(DrillProgressSummary.resultText(b, d.scoring(for: b.level))).font(.rounded(12, .bold).monospacedDigit()).foregroundStyle(Neu.positive)
                                }
                                trendIcon(summary.trend, higherIsBetter: { if case .score(_, let h) = d.scoring { return h }; return true }())
                            }
                            .padding(10).neuInset(radius: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func trendIcon(_ pts: [(Date, Double)], higherIsBetter: Bool) -> some View {
        if pts.count >= 4 {
            let half = pts.count / 2
            let early = pts.prefix(half).map(\.1).reduce(0, +) / Double(half)
            let late = pts.suffix(half).map(\.1).reduce(0, +) / Double(half)
            let better = higherIsBetter ? late > early * 1.05 : late < early * 0.95
            let worse = higherIsBetter ? late < early * 0.95 : late > early * 1.05
            Image(systemName: better ? "arrow.up.right" : (worse ? "arrow.down.right" : "arrow.right"))
                .font(.system(size: 12, weight: .bold)).foregroundStyle(better ? Neu.positive : (worse ? Neu.negative : Neu.textSecondary))
                .accessibilityLabel(better ? "Improving" : (worse ? "Getting worse" : "Steady"))
        }
    }

    @ViewBuilder private var faultsCard: some View {
        let recent = logs.filter { $0.date > .now.addingTimeInterval(-30 * 86400) }
        let counts = recent.reduce(into: [String: Int]()) { acc, l in
            for f in store.drill(id: l.drillID)?.faults ?? [] { acc[f, default: 0] += 1 }
        }
        let top = counts.sorted { $0.value > $1.value }.prefix(5).compactMap { k, v in store.fault(id: k).map { ($0, v) } }
        if !top.isEmpty {
            NeuCard {
                SectionTitle(text: "Faults you've worked on (30 days)")
                let maxV = Double(top.first?.1 ?? 1)
                ForEach(top, id: \.0.id) { f, n in
                    NavigationLink { FaultDetailView(fault: f) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(f.name).font(.rounded(13, .semibold)).foregroundStyle(Neu.text)
                                Spacer()
                                Text("\(n) drill\(n == 1 ? "" : "s")").font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                            }
                            GeometryReader { g in
                                Capsule().fill(Neu.accent.opacity(0.8)).frame(width: g.size.width * Double(n) / maxV, height: 6)
                            }
                            .frame(height: 6)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var sessionsCard: some View {
        if !sessions.isEmpty {
            NeuCard {
                SectionTitle(text: "Sessions")
                ForEach(sessions.prefix(10)) { s in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.planName).font(.rounded(14, .semibold))
                            Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                            if !s.notes.isEmpty { Text(s.notes).font(.rounded(11)).foregroundStyle(Neu.textSecondary).lineLimit(2) }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(s.minutes) min").font(.rounded(13, .bold))
                            Text("\(s.blocksCompleted)/\(s.blocksTotal) drills").font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                        }
                    }
                    .padding(10).neuInset(radius: 12)
                }
                if sessions.count > 10 { Text("+ \(sessions.count - 10) earlier").font(.rounded(11)).foregroundStyle(Neu.textSecondary) }
            }
        }
    }
}
