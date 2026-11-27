import SwiftUI
import SwiftData
import Charts

struct HomeView: View {
    @Binding var activeRound: Round?
    @Binding var showStart: Bool
    @Binding var tab: AppTab
    @Query(sort: \Round.date, order: .reverse) private var rounds: [Round]
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0
    @State private var showSettings = false

    private var hcp: Double { mode == "handicap" ? handicap : 0 }
    private var finished: [Round] { rounds.filter(\.finished) }
    private var inProgress: Round? { rounds.first { !$0.finished } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if let r = inProgress { resumeCard(r) }
                    if let last = finished.first {
                        latestCard(last)
                        trendCard
                        insightCards
                    } else {
                        emptyCard
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Golfie")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private func resumeCard(_ r: Round) -> some View {
        Button { activeRound = r } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Round in progress").font(.rounded(13, .semibold)).foregroundStyle(Neu.accent)
                    Text(r.courseName).font(.rounded(18, .bold))
                    Text("\(Set(r.shots.map(\.hole)).count) of \(r.holeCount) holes started")
                        .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                }
                Spacer()
                Image(systemName: "play.fill").font(.title3).foregroundStyle(Neu.accent)
                    .frame(width: 48, height: 48).neuInset(radius: 24)
            }
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(NeuButtonStyle(radius: 22))
    }

    private func latestCard(_ r: Round) -> some View {
        let sg = StrokesGained.evaluate(r.shotData, handicap: hcp)
        let stats = RoundStats.compute(r)
        return NavigationLink { RoundDetailView(round: r) } label: {
            NeuCard {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle(text: "Last round")
                    Spacer()
                    Text(BaselineSettings.label(mode: mode, handicap: handicap))
                        .font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.courseName).font(.rounded(17, .bold))
                        Text("\(stats.strokes) (\(scoreToPar(stats.strokes - stats.par)))  ·  \(r.date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Neu.sgText(sg.total)).font(.rounded(34, .heavy)).foregroundStyle(Neu.sgColor(sg.total))
                        Text("SG total").font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(SGCategory.allCases) { c in
                        StatTile(title: c.short, value: Neu.sgText(sg.total(c), digits: 1), color: Neu.sgColor(sg.total(c)))
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var trendCard: some View {
        let recent = Array(finished.prefix(10).reversed())
        let points = recent.enumerated().map { i, r in
            (i + 1, StrokesGained.evaluate(r.shotData, handicap: hcp).total)
        }
        return NeuCard {
            SectionTitle(text: "SG trend · last \(points.count)")
            Chart {
                RuleMark(y: .value("Baseline", 0)).foregroundStyle(Neu.textSecondary.opacity(0.4))
                ForEach(points, id: \.0) { p in
                    LineMark(x: .value("Round", p.0), y: .value("SG", p.1))
                        .interpolationMethod(.catmullRom).foregroundStyle(Neu.accent)
                    PointMark(x: .value("Round", p.0), y: .value("SG", p.1))
                        .foregroundStyle(Neu.sgColor(p.1))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.15)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
            .frame(height: 140)
        }
    }

    private var insightCards: some View {
        let evals = finished.prefix(10).map { StrokesGained.evaluate($0.shotData, handicap: hcp) }
        return ForEach(Insights.all(Array(evals))) { ins in InsightCard(insight: ins) }
    }

    private var emptyCard: some View {
        NeuCard {
            Image(systemName: "flag.2.crossed.fill").font(.system(size: 34)).foregroundStyle(Neu.accent)
                .frame(width: 70, height: 70).neuInset(radius: 20)
            Text("Log your first round").font(.rounded(20, .bold))
            Text("Tap the green flag to start a round. Add a course first, or load demo rounds from Settings to explore.")
                .font(.rounded(14)).foregroundStyle(Neu.textSecondary)
            Button { showStart = true } label: {
                Text("Start Round").font(.rounded(16, .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            .buttonStyle(NeuButtonStyle(tint: Neu.accent))
        }
    }
}

func scoreToPar(_ v: Int) -> String { v == 0 ? "E" : (v > 0 ? "+\(v)" : "\(v)") }
