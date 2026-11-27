import SwiftUI
import SwiftData
import Charts

struct StatsView: View {
    @Query(filter: #Predicate<Round> { $0.finished }, sort: \Round.date, order: .reverse) private var rounds: [Round]
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0
    @State private var window = 10

    var body: some View {
        let hcp = mode == "handicap" ? handicap : 0
        let recent = Array(rounds.prefix(window))
        let evals = recent.map { StrokesGained.evaluate($0.shotData, handicap: hcp) }
        let stats = recent.map { RoundStats.compute($0) }

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 10) {
                        ForEach([5, 10, 20], id: \.self) { n in
                            NeuChip(title: "Last \(n)", selected: window == n) { window = n }
                        }
                    }
                    if recent.isEmpty {
                        NeuCard {
                            Text("No finished rounds yet").font(.rounded(18, .bold))
                            Text("Stats appear after you finish a round.").font(.rounded(14)).foregroundStyle(Neu.textSecondary)
                        }
                    } else {
                        averagesCard(evals)
                        trendCard(recent: recent, evals: evals)
                        traditionalCard(stats)
                        approachCard(evals)
                        ForEach(Insights.all(evals)) { ins in InsightCard(insight: ins) }
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Stats")
        }
    }

    private func averagesCard(_ evals: [RoundSG]) -> some View {
        let avg = Insights.averages(evals)
        let total = avg.values.reduce(0, +)
        return NeuCard {
            HStack {
                SectionTitle(text: "Avg SG per round")
                Spacer()
                Text(Neu.sgText(total)).font(.rounded(24, .heavy)).foregroundStyle(Neu.sgColor(total))
            }
            SGBars(values: avg)
            Text(BaselineSettings.label(mode: mode, handicap: handicap))
                .font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
        }
    }

    private func trendCard(recent: [Round], evals: [RoundSG]) -> some View {
        struct Pt: Identifiable { var id: String { "\(idx)-\(cat)" }; var idx: Int; var cat: String; var value: Double }
        let ordered = Array(evals.reversed())
        var pts: [Pt] = []
        for (i, e) in ordered.enumerated() {
            for c in SGCategory.allCases { pts.append(Pt(idx: i + 1, cat: c.short, value: e.total(c))) }
        }
        return NeuCard {
            SectionTitle(text: "Category trends")
            Chart(pts) { p in
                LineMark(x: .value("Round", p.idx), y: .value("SG", p.value))
                    .foregroundStyle(by: .value("Category", p.cat))
                    .interpolationMethod(.catmullRom)
            }
            .chartForegroundStyleScale([
                "OTT": Color(red: 0.36, green: 0.65, blue: 1.0),
                "APP": Neu.accent,
                "ARG": Color.orange,
                "PUTT": Color(red: 0.8, green: 0.55, blue: 1.0),
            ])
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.15)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
            .chartLegend(position: .bottom)
            .frame(height: 180)
        }
    }

    private func traditionalCard(_ stats: [RoundStats]) -> some View {
        let n = Double(max(stats.count, 1))
        func pct(_ num: Int, _ den: Int) -> String { den == 0 ? "–" : "\(Int((Double(num) / Double(den) * 100).rounded()))%" }
        let fir = pct(stats.reduce(0) { $0 + $1.fairwaysHit }, stats.reduce(0) { $0 + $1.fairwayChances })
        let gir = pct(stats.reduce(0) { $0 + $1.girCount }, stats.reduce(0) { $0 + $1.completed.count })
        let scr = pct(stats.reduce(0) { $0 + $1.scrambles }, stats.reduce(0) { $0 + $1.scrambleChances })
        let putts = Double(stats.reduce(0) { $0 + $1.putts }) / n
        let score = Double(stats.reduce(0) { $0 + $1.strokes }) / n
        let pens = Double(stats.reduce(0) { $0 + $1.penalties }) / n
        return NeuCard {
            SectionTitle(text: "Averages")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                StatTile(title: "Score", value: String(format: "%.1f", score))
                StatTile(title: "Fairways", value: fir)
                StatTile(title: "GIR", value: gir)
                StatTile(title: "Putts", value: String(format: "%.1f", putts))
                StatTile(title: "Scrambling", value: scr)
                StatTile(title: "Penalties", value: String(format: "%.1f", pens))
            }
        }
    }

    private func approachCard(_ evals: [RoundSG]) -> some View {
        let shots = evals.flatMap(\.shots).filter { $0.category == .approach }
        let n = Double(max(evals.count, 1))
        let rows: [(String, Double, Int)] = Insights.approachBuckets.map { label, range in
            let s = shots.filter { range.contains($0.shot.startDist) }
            return (label, s.reduce(0) { $0 + $1.value } / n, s.count)
        }
        return NeuCard {
            SectionTitle(text: "Approach by distance (per round)")
            ForEach(rows, id: \.0) { r in
                HStack {
                    Text(r.0).font(.rounded(14, .semibold))
                    Text("\(r.2) shots").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                    Spacer()
                    Text(r.2 == 0 ? "–" : Neu.sgText(r.1)).font(.rounded(15, .bold))
                        .foregroundStyle(r.2 == 0 ? Neu.textSecondary : Neu.sgColor(r.1))
                }
                .padding(12).neuInset(radius: 12)
            }
        }
    }
}
