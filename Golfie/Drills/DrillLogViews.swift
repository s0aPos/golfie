import SwiftUI
import SwiftData
import Charts

// MARK: - Log a session

/// Records one practice session. Pass `existing` to edit a past session.
/// A result measured elsewhere (the camera) to start the sheet with.
struct DrillResultPrefill: Equatable {
    var made: Int?
    var attempts: Int?
    var score: Double?
    var notes: String = ""
    var fromCamera = true
}

struct LogDrillSheet: View {
    let drill: GolfDrill
    var existing: DrillLog?
    var level: DrillLevel = .standard
    var prefill: DrillResultPrefill? = nil
    var onSaved: ((DrillLog) -> Void)? = nil
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now
    @State private var made = 0
    @State private var attempts = 10
    @State private var scoreText = ""
    @State private var minutes = 10
    @State private var notes = ""
    @State private var confirmDelete = false

    private var scoring: DrillScoring { drill.scoring(for: existing?.level ?? level) }
    private var scoreValue: Double? { Double(scoreText.replacingOccurrences(of: ",", with: ".")) }
    private var canSave: Bool {
        if case .score = scoring { return scoreValue != nil }
        return true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(drill.name).font(.rounded(22, .heavy))
                        Text("\((existing?.level ?? level).label) · Goal: \(drill.goal(for: existing?.level ?? level))").font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    NeuCard {
                        SectionTitle(text: "Result")
                        Text(scoring.prompt).font(.rounded(14, .medium)).foregroundStyle(Neu.textSecondary)
                        switch scoring {
                        case .rate:
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(made)").font(.rounded(44, .heavy)).foregroundStyle(Neu.accent)
                                Text("of \(attempts)").font(.rounded(20, .bold)).foregroundStyle(Neu.textSecondary)
                                Spacer()
                                if attempts > 0 {
                                    Text("\(Int((Double(made) / Double(attempts) * 100).rounded()))%")
                                        .font(.rounded(18, .bold)).foregroundStyle(Neu.textSecondary)
                                }
                            }
                            if attempts <= 25 {
                                // One tap to set the result.
                                ScrollViewReader { proxy in
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(0...attempts, id: \.self) { n in
                                                Button { made = n } label: {
                                                    Text("\(n)").font(.rounded(16, .bold))
                                                        .frame(width: 40, height: 40)
                                                        .foregroundStyle(made == n ? Neu.accent : Neu.text)
                                                        .modifier(NumberSurface(selected: made == n))
                                                }
                                                .buttonStyle(.plain)
                                                .id(n)
                                                .accessibilityLabel("\(n) made")
                                                .accessibilityAddTraits(made == n ? .isSelected : [])
                                            }
                                        }
                                        .padding(.vertical, 6).padding(.horizontal, 4)
                                    }
                                    .onAppear { proxy.scrollTo(made, anchor: .center) }
                                }
                                .sensoryFeedback(.selection, trigger: made)
                            } else {
                                NeuRow(title: "Made") { Stepper("", value: $made, in: 0...attempts).labelsHidden() }
                            }
                            NeuRow(title: "Attempts") { Stepper("", value: $attempts, in: 1...100).labelsHidden() }
                        case .score(let unit, let higher):
                            HStack(spacing: 8) {
                                TextField("0", text: $scoreText)
                                    .keyboardType(.decimalPad)
                                    .font(.rounded(36, .heavy)).foregroundStyle(Neu.accent)
                                    .frame(maxWidth: 140)
                                Text(unit).font(.rounded(16, .semibold)).foregroundStyle(Neu.textSecondary)
                                Spacer()
                            }
                            .padding(12).neuInset(radius: 14)
                            NeuNote(higher ? "Higher is better." : "Lower is better.")
                        case .done:
                            Label("Session complete", systemImage: "checkmark.seal.fill")
                                .font(.rounded(16, .bold)).foregroundStyle(Neu.positive)
                        }
                    }

                    NeuCard {
                        NeuRow(title: "Minutes") { Stepper("\(minutes)", value: $minutes, in: 0...240, step: 5).fixedSize() }
                        DatePicker("When", selection: $date, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                            .font(.rounded(15, .medium))
                        TextField("Notes (what felt good, what to fix)", text: $notes, axis: .vertical)
                            .lineLimit(2...5).font(.rounded(14)).padding(12).neuInset(radius: 12)
                    }

                    if existing != nil {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete session", systemImage: "trash").font(.rounded(15, .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.negative))
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .neuScreen()
            .navigationTitle(existing == nil ? "Log session" : "Edit session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Save", action: save).fontWeight(.bold).disabled(!canSave) }
            }
            .confirmationDialog("Delete this session?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete session", role: .destructive) {
                    if let existing { ctx.delete(existing); try? ctx.save() }
                    dismiss()
                }
            } message: { Text("This can't be undone.") }
            .onAppear(perform: load)
        }
        .presentationBackground(Neu.base)
    }

    private func load() {
        if let e = existing {
            date = e.date
            made = e.made ?? 0
            attempts = e.attempts ?? attempts
            scoreText = e.score.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? ""
            minutes = e.minutes ?? drill.minutes
            notes = e.notes
        } else {
            minutes = drill.minutes
            if case .rate(let n) = scoring { attempts = n }
            if let p = prefill {
                if let a = p.attempts { attempts = max(1, a) }
                if let m = p.made { made = min(m, attempts) }
                if let s = p.score { scoreText = s.formatted(.number.precision(.fractionLength(0...1))) }
                notes = p.notes
            }
        }
    }

    private func save() {
        let log = existing ?? DrillLog(drillID: drill.id, level: level, source: prefill?.fromCamera == true ? "camera" : nil)
        log.date = date
        log.minutes = minutes
        log.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        switch scoring {
        case .rate: log.made = min(made, attempts); log.attempts = attempts; log.score = nil
        case .score: log.score = scoreValue; log.made = nil; log.attempts = nil
        case .done: log.made = nil; log.attempts = nil; log.score = nil
        }
        if existing == nil { ctx.insert(log) }
        try? ctx.save()
        onSaved?(log)
        dismiss()
    }
}

private struct NumberSurface: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: 12) } else { content.neuRaised(radius: 12, depth: 3) }
    }
}

// MARK: - History on the drill page

struct DrillHistoryCard: View {
    let drill: GolfDrill
    var level: DrillLevel = .standard
    @Query private var logs: [DrillLog]
    @State private var logging = false
    @State private var editing: DrillLog?

    init(drill: GolfDrill, level: DrillLevel = .standard) {
        self.drill = drill
        self.level = level
        let id = drill.id
        _logs = Query(filter: #Predicate<DrillLog> { $0.drillID == id }, sort: \DrillLog.date, order: .reverse)
    }

    var body: some View {
        let summary = DrillProgressSummary.make(logs, scoring: drill.scoring)
        NeuCard {
            HStack {
                SectionTitle(text: "Your practice")
                Spacer()
                if summary.sessions > 0 {
                    Text("\(summary.sessions) session\(summary.sessions == 1 ? "" : "s") · \(summary.totalMinutes) min")
                        .font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                }
            }

            Button { logging = true } label: {
                Label("Log a session", systemImage: "plus.circle.fill").font(.rounded(16, .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
            }
            .buttonStyle(NeuButtonStyle(tint: Neu.accent))

            if logs.isEmpty {
                NeuNote("Log each time you do this drill to track your best and see the trend.")
            } else {
                HStack(spacing: 10) {
                    StatTile(title: "Last", value: summary.last.map { DrillProgressSummary.resultText($0, drill.scoring(for: $0.level)) } ?? "—")
                    if summary.best != nil {
                        StatTile(title: "Best", value: summary.best.map { DrillProgressSummary.resultText($0, drill.scoring(for: $0.level)) } ?? "—",
                                 color: Neu.positive)
                    }
                }

                if summary.trend.count >= 2 { trendChart(summary.trend) }

                VStack(spacing: 8) {
                    ForEach(logs.prefix(8)) { l in
                        Button { editing = l } label: { row(l, isBest: l.persistentModelID == summary.best?.persistentModelID) }
                            .buttonStyle(.plain)
                    }
                }
                if logs.count > 8 {
                    Text("+ \(logs.count - 8) older sessions").font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                }
            }
        }
        .sheet(isPresented: $logging) { LogDrillSheet(drill: drill, level: level) }
        .sheet(item: $editing) { l in LogDrillSheet(drill: drill, existing: l) }
    }

    private func trendChart(_ pts: [(Date, Double)]) -> some View {
        let isRate: Bool = { if case .rate = drill.scoring { return true }; return false }()
        return VStack(alignment: .leading, spacing: 6) {
            Text(isRate ? "Success rate (%)" : "Score").font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)
            Chart(Array(pts.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Date", p.0), y: .value("Value", p.1))
                    .foregroundStyle(Neu.accent).interpolationMethod(.catmullRom)
                PointMark(x: .value("Date", p.0), y: .value("Value", p.1)).foregroundStyle(Neu.accent)
            }
            .chartYScale(domain: yDomain(pts, isRate: isRate))
            .chartXAxis {
                // Within a single day, label times; otherwise label dates (avoids "Nov 27, Nov 27, Nov 27").
                let sameDay = Calendar.current.isDate(pts.first!.0, inSameDayAs: pts.last!.0)
                AxisMarks(values: .automatic(desiredCount: 4)) {
                    AxisValueLabel(format: sameDay ? .dateTime.hour().minute() : .dateTime.month(.abbreviated).day())
                        .foregroundStyle(Neu.textSecondary)
                }
            }
            .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
            .frame(height: 120)
        }
    }

    /// 0–100 for success rates; otherwise the data's range with a little padding.
    private func yDomain(_ pts: [(Date, Double)], isRate: Bool) -> ClosedRange<Double> {
        if isRate { return 0...100 }
        let v = pts.map(\.1)
        let lo = v.min() ?? 0, hi = v.max() ?? 1
        let pad = max(1, (hi - lo) * 0.15)
        return (lo - pad)...(hi + pad)
    }

    private func row(_ l: DrillLog, isBest: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(l.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())).font(.rounded(13, .semibold))
                    if l.levelRaw != nil && l.level != .standard {
                        Text(l.level.label).font(.rounded(10, .bold)).foregroundStyle(Neu.accent)
                    }
                    if l.source == "camera" {
                        Image(systemName: "camera.fill").font(.system(size: 9)).foregroundStyle(Neu.textSecondary)
                    }
                }
                if !l.notes.isEmpty {
                    Text(l.notes).font(.rounded(11)).foregroundStyle(Neu.textSecondary).lineLimit(1)
                }
            }
            Spacer()
            if isBest { Image(systemName: "trophy.fill").font(.system(size: 11)).foregroundStyle(.yellow) }
            Text(DrillProgressSummary.resultText(l, drill.scoring(for: l.level))).font(.rounded(13, .bold).monospacedDigit())
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(10)
        .neuInset(radius: 12)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit this session")
    }
}

// MARK: - Library summary

struct PracticeSummaryCard: View {
    let logs: [DrillLog]

    var body: some View {
        let s = PracticeSummary.make(logs)
        NeuCard(padding: 14) {
            HStack {
                SectionTitle(text: "Your practice")
                Spacer()
                if s.dayStreak > 0 {
                    Label("\(s.dayStreak)-day streak", systemImage: "flame.fill").font(.rounded(12, .bold)).foregroundStyle(.orange)
                }
            }
            HStack(spacing: 10) {
                StatTile(title: "This week", value: "\(s.sessionsThisWeek) session\(s.sessionsThisWeek == 1 ? "" : "s")")
                StatTile(title: "Minutes", value: "\(s.minutesThisWeek)")
                StatTile(title: "All time", value: "\(s.totalSessions)")
            }
        }
    }
}
