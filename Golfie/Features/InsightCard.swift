import SwiftUI
import SwiftData

/// A strokes-gained insight with the library drills that target it. Must sit inside a NavigationStack.
struct InsightCard: View {
    let insight: Insight
    @Query(sort: \DrillLog.date, order: .reverse) private var logs: [DrillLog]

    private var drills: [GolfDrill] { insight.drillIDs.compactMap(GolfDrillCatalog.drill(id:)) }

    var body: some View {
        NeuCard {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: insight.value < 0 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .foregroundStyle(Neu.sgColor(insight.value))
                    .frame(width: 42, height: 42).neuInset(radius: 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(insight.title).font(.rounded(16, .bold))
                    Text(insight.detail).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !drills.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Try these drills")
                    if let r = insight.drillReason {
                        Text(r).font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(drills) { d in
                        NavigationLink { GolfDrillDetailView(drill: d) } label: { row(d) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func row(_ d: GolfDrill) -> some View {
        HStack(spacing: 12) {
            DrillDiagramView(diagram: d.diagram, showsLabels: false)
                .frame(width: 160, height: 116)
                .scaleEffect(56.0 / 160.0)
                .frame(width: 56, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).font(.rounded(14, .bold)).foregroundStyle(Neu.text)
                if let last = logs.first(where: { $0.drillID == d.id }) {
                    Text("Practised \(last.date.formatted(.relative(presentation: .named))) · \(DrillProgressSummary.resultText(last, d.scoring))")
                        .font(.rounded(11, .semibold)).foregroundStyle(Neu.positive)
                } else {
                    Text("\(d.group.rawValue) · \(d.minutes) min · Not practised yet")
                        .font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(8)
        .neuInset(radius: 12)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the drill")
    }
}
