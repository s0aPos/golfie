import SwiftUI

struct HistoryView: View {
    @Environment(StrokeStore.self) private var strokes
    @State private var window = 10
    @State private var pendingDelete: StrokeRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Putting History").font(.rounded(28, .heavy))
                    if strokes.records.isEmpty {
                        NeuCard {
                            Image(systemName: "figure.golf").font(.system(size: 28)).foregroundStyle(Neu.accent)
                                .frame(width: 60, height: 60).neuInset(radius: 18)
                            Text("No strokes yet").font(.rounded(18, .bold))
                            NeuNote("Record a stroke on the Capture tab, or tap the wand there for a demo stroke.")
                        }
                    } else {
                        HStack(alignment: .top, spacing: 18) {
                            NeuCard {
                                SectionTitle(text: "Session summary")
                                NeuSegmented(selection: $window, options: [(5, "Last 5"), (10, "Last 10"), (25, "Last 25"), (Int.max, "All")])
                                summaryTable
                            }
                            .frame(maxWidth: 430)
                            VStack(spacing: 12) {
                                SectionTitle(text: "Strokes").frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(strokes.records) { r in
                                    NavigationLink { ResultView(record: r) } label: { row(r) }
                                        .buttonStyle(.plain)
                                        .contextMenu {
                                            Button("Delete stroke", role: .destructive) { pendingDelete = r }
                                        }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Neu.base.ignoresSafeArea())
            .foregroundStyle(Neu.text)
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("Delete this stroke and its video?", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete stroke", role: .destructive) {
                    if let r = pendingDelete { strokes.delete([r.id]) }
                    pendingDelete = nil
                }
            } message: { Text("This can't be undone.") }
        }
    }

    private var recent: [StrokeMetrics] { Array(strokes.records.prefix(window)).map(\.metrics) }

    private var summaryTable: some View {
        let rows: [(String, KeyPath<StrokeMetrics, Double?>, Int)] = [
            ("Face at impact (° open)", \.faceAtImpact, 2),
            ("Path (° in-to-out)", \.pathImpactZone, 2),
            ("Face to path", \.faceToPath, 2),
            ("Start line (° away)", \.startLineAway, 2),
            ("Strike offset (mm to toe)", \.impactOffset, 1),
            ("Putter speed (m/s)", \.headSpeedImpact, 2),
            ("Tempo ratio", \.tempoRatio, 2),
            ("Backswing length (mm)", \.backswingLength, 0),
            ("Score", \.score, 0)
        ]
        return VStack(spacing: 0) {
            HStack {
                Text("\(recent.count) strokes").foregroundStyle(Neu.textSecondary)
                Spacer()
                Text("mean").frame(width: 64, alignment: .trailing); Text("± σ").frame(width: 56, alignment: .trailing)
            }.font(.rounded(11, .bold)).padding(.bottom, 6)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                let vals = recent.compactMap { $0[keyPath: row.1] }
                HStack {
                    Text(row.0).font(.rounded(13))
                    Spacer()
                    Text(vals.isEmpty ? "—" : String(format: "%.\(row.2)f", mean(vals))).fontWeight(.semibold).frame(width: 64, alignment: .trailing)
                    Text(vals.count > 1 ? String(format: "%.\(row.2)f", stdDev(vals)) : "—").foregroundStyle(Neu.textSecondary).frame(width: 56, alignment: .trailing)
                }
                .font(.rounded(13).monospacedDigit()).padding(.vertical, 6)
                Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1)
            }
        }
        .padding(12).neuInset(radius: 14)
    }

    private func row(_ r: StrokeRecord) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.date.formatted(date: .abbreviated, time: .shortened)).font(.rounded(14, .bold))
                    if let id = r.drillID, let d = DrillCatalog.drill(id: id) {
                        Text(d.name).font(.rounded(10, .bold)).foregroundStyle(Neu.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2).neuInset(radius: 6)
                    }
                }
                Text("Face \(Fmt.face(r.metrics.faceAtImpact)) · Path \(Fmt.path(r.metrics.pathImpactZone ?? r.metrics.pathAtImpact))")
                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            if let s = r.metrics.score {
                Text("\(Int(s.rounded()))").font(.rounded(20, .heavy)).foregroundStyle(puttScoreColor(s))
                    .frame(width: 50, height: 40).neuInset(radius: 12)
            }
        }
        .padding(14)
        .neuRaised(radius: 18, depth: 4)
    }
}
