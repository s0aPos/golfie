import SwiftUI
import SwiftData
import Charts

struct RoundsView: View {
    @Binding var activeRound: Round?
    @Query(sort: \Round.date, order: .reverse) private var rounds: [Round]
    @Environment(\.modelContext) private var ctx
    @State private var pendingDelete: Round?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    if rounds.isEmpty {
                        NeuCard {
                            Text("No rounds yet").font(.rounded(18, .bold))
                            Text("Start one with the green flag.").font(.rounded(14)).foregroundStyle(Neu.textSecondary)
                        }
                    }
                    ForEach(rounds) { r in
                        if r.finished {
                            NavigationLink { RoundDetailView(round: r) } label: { RoundRow(round: r) }
                                .buttonStyle(.plain)
                                .contextMenu { Button("Delete", role: .destructive) { pendingDelete = r } }
                        } else {
                            Button { activeRound = r } label: { RoundRow(round: r) }
                                .buttonStyle(.plain)
                                .contextMenu { Button("Delete", role: .destructive) { pendingDelete = r } }
                        }
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Rounds")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { CoursesView() } label: { Label("Courses", systemImage: "map.fill") }
                }
            }
            .confirmationDialog("Delete this round?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete round", role: .destructive) {
                    if let r = pendingDelete { ctx.delete(r); try? ctx.save() }
                    pendingDelete = nil
                }
            } message: { Text("This can't be undone.") }
        }
    }
}

struct RoundRow: View {
    var round: Round
    var body: some View {
        let stats = RoundStats.compute(round)
        let sg = StrokesGained.evaluate(round)
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(round.date.formatted(.dateTime.day())).font(.rounded(20, .heavy))
                Text(round.date.formatted(.dateTime.month(.abbreviated))).font(.rounded(11, .semibold))
                    .foregroundStyle(Neu.textSecondary)
            }
            .frame(width: 52, height: 52).neuInset(radius: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(round.courseName).font(.rounded(16, .bold)).lineLimit(1)
                Text(round.finished
                     ? "\(stats.strokes) (\(scoreToPar(stats.strokes - stats.par))) · \(stats.completed.count) holes · \(stats.putts) putts"
                     : "In progress · tap to resume")
                    .font(.rounded(12)).foregroundStyle(round.finished ? Neu.textSecondary : Neu.accent)
            }
            Spacer()
            if round.finished {
                Text(Neu.sgText(sg.total, digits: 1)).font(.rounded(18, .heavy)).foregroundStyle(Neu.sgColor(sg.total))
            } else {
                Image(systemName: "play.fill").foregroundStyle(Neu.accent)
            }
        }
        .padding(14)
        .neuRaised(radius: 20, depth: 5)
    }
}

struct RoundDetailView: View {
    var round: Round
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0
    @State private var selectedHole: HoleResult?
    @State private var showEdit = false

    var body: some View {
        let hcp = mode == "handicap" ? handicap : 0
        let sg = StrokesGained.evaluate(round.shotData, handicap: hcp)
        let stats = RoundStats.compute(round)
        ScrollView {
            VStack(spacing: 20) {
                NeuCard {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(stats.strokes)").font(.rounded(40, .heavy))
                            Text(scoreToPar(stats.strokes - stats.par)).font(.rounded(15, .bold)).foregroundStyle(Neu.textSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(Neu.sgText(sg.total)).font(.rounded(32, .heavy)).foregroundStyle(Neu.sgColor(sg.total))
                            Text(BaselineSettings.label(mode: mode, handicap: handicap))
                                .font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                        }
                    }
                    SGBars(values: sg.byCategory)
                }

                NeuCard {
                    SectionTitle(text: "Traditional stats")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        StatTile(title: "Fairways", value: "\(stats.fairwaysHit)/\(stats.fairwayChances)")
                        StatTile(title: "GIR", value: "\(stats.girCount)/\(stats.completed.count)")
                        StatTile(title: "Putts", value: "\(stats.putts)")
                        StatTile(title: "Scrambling", value: "\(stats.scrambles)/\(stats.scrambleChances)")
                        StatTile(title: "Up & down", value: "\(stats.upAndDowns)")
                        StatTile(title: "Penalties", value: "\(stats.penalties)",
                                 color: stats.penalties > 0 ? Neu.negative : Neu.text)
                    }
                    let misses = Dictionary(grouping: stats.holes.compactMap(\.teeMiss).filter { $0 != .none }, by: { $0 })
                    if !misses.isEmpty {
                        Text("Tee misses: " + misses.map { "\($0.key.label) \($0.value.count)" }.sorted().joined(separator: " · "))
                            .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                    }
                }

                NeuCard {
                    SectionTitle(text: "Scorecard · tap a hole")
                    Scorecard(stats: stats, sg: sg) { selectedHole = $0 }
                }

                NeuCard {
                    SectionTitle(text: "Biggest swings")
                    let ranked = sg.shots.sorted { abs($0.value) > abs($1.value) }.prefix(6)
                    ForEach(Array(ranked), id: \.self) { s in
                        HStack {
                            Text("H\(s.shot.hole)").font(.rounded(13, .bold)).foregroundStyle(Neu.textSecondary)
                                .frame(width: 34, alignment: .leading)
                            ShotRow(shot: s.shot, sg: s.value)
                        }
                    }
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle(round.courseName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showEdit = true } label: { Label("Edit", systemImage: "pencil") }
                    .accessibilityLabel("Edit round")
            }
        }
        .sheet(isPresented: $showEdit) { RoundEditView(round: round) }
        .sheet(item: $selectedHole) { h in
            HoleDetailSheet(hole: h, shots: sg.shots.filter { $0.shot.hole == h.hole })
                .presentationDetents([.medium, .large])
        }
    }
}

struct SGBars: View {
    var values: [SGCategory: Double]
    var body: some View {
        Chart(SGCategory.allCases) { c in
            BarMark(x: .value("Category", c.short), y: .value("SG", values[c] ?? 0))
                .foregroundStyle(Neu.sgColor(values[c] ?? 0).gradient)
                .cornerRadius(6)
                .annotation(position: (values[c] ?? 0) >= 0 ? .top : .bottom) {
                    Text(Neu.sgText(values[c] ?? 0, digits: 1)).font(.rounded(11, .bold))
                        .foregroundStyle(Neu.textSecondary)
                }
        }
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
        .frame(height: 150)
    }
}

struct Scorecard: View {
    var stats: RoundStats
    var sg: RoundSG
    var onTap: (HoleResult) -> Void

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 9)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(stats.holes) { h in
                Button { onTap(h) } label: {
                    VStack(spacing: 2) {
                        Text("\(h.hole)").font(.rounded(10, .semibold)).foregroundStyle(Neu.textSecondary)
                        Text(h.completed ? "\(h.strokes)" : "–").font(.rounded(16, .heavy))
                            .foregroundStyle(color(h))
                        Text("p\(h.par)").font(.rounded(9)).foregroundStyle(Neu.textSecondary)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .neuInset(radius: 10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func color(_ h: HoleResult) -> Color {
        guard h.completed else { return Neu.textSecondary }
        switch h.toPar {
        case ..<0: return Neu.positive
        case 0: return Neu.text
        case 1: return Color.orange
        default: return Neu.negative
        }
    }
}

struct HoleDetailSheet: View {
    var hole: HoleResult
    var shots: [ShotSG]
    var body: some View {
        let total = shots.reduce(0) { $0 + $1.value }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Hole \(hole.hole) · Par \(hole.par)").font(.rounded(22, .heavy))
                    Spacer()
                    Text(Neu.sgText(total)).font(.rounded(22, .heavy)).foregroundStyle(Neu.sgColor(total))
                }
                HStack(spacing: 10) {
                    StatTile(title: "Score", value: "\(hole.strokes)")
                    StatTile(title: "Putts", value: "\(hole.putts)")
                    StatTile(title: "GIR", value: hole.gir ? "Yes" : "No")
                }
                ForEach(shots, id: \.self) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.category.label).font(.rounded(11, .bold)).foregroundStyle(Neu.textSecondary)
                        ShotRow(shot: s.shot, sg: s.value)
                    }
                }
            }
            .padding(20)
        }
        .neuScreen()
    }
}
