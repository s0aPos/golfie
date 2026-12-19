import SwiftUI

/// "What's going wrong?" → a fault → its likely causes → the drills that fix each cause.
struct FaultFinderView: View {
    @Environment(DrillStore.self) private var store
    @State private var group: FaultGroup?

    private var shown: [Fault] { store.faults.filter { group == nil || $0.group == group } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NeuNote("Pick the problem you see most. Each one lists the likely causes and the drills that fix them.")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    filterChip("All", group == nil) { group = nil }
                    ForEach(FaultGroup.allCases) { g in filterChip(g.rawValue, group == g) { group = group == g ? nil : g } }
                }
                .padding(.vertical, 6).padding(.horizontal, 4)
            }
            .padding(.horizontal, -4)

            LazyVStack(spacing: 12) {
                ForEach(shown) { f in
                    NavigationLink { FaultDetailView(fault: f) } label: { FaultRow(fault: f) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func filterChip(_ t: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.rounded(14, .semibold)).padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(on ? Neu.accent : Neu.text)
                .modifier(SelectableSurface(selected: on, radius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct SelectableSurface: ViewModifier {
    var selected: Bool
    var radius: CGFloat = 12
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: radius) } else { content.neuRaised(radius: radius, depth: 3) }
    }
}

struct FaultRow: View {
    let fault: Fault
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: fault.group.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Neu.accent)
                .frame(width: 44, height: 44).neuInset(radius: 13)
            VStack(alignment: .leading, spacing: 4) {
                Text(fault.name).font(.rounded(16, .bold))
                Text(fault.summary).font(.rounded(12)).foregroundStyle(Neu.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text("\(fault.allDrillIDs.count)").font(.rounded(12, .bold)).foregroundStyle(Neu.textSecondary)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(12).neuRaised(radius: 18, depth: 5)
        .accessibilityElement(children: .combine)
    }
}

struct FaultDetailView: View {
    let fault: Fault
    @Environment(DrillStore.self) private var store
    @State private var running: RunnablePlan?

    /// A ready-made session: the first drill for each cause, then the rest, about 40 minutes.
    private var fixPlan: PracticePlan {
        var ids: [String] = []
        for c in fault.causes { if let d = c.drills.first?.id, !ids.contains(d) { ids.append(d) } }
        for id in fault.allDrillIDs where !ids.contains(id) && ids.count < 5 { ids.append(id) }
        let blocks = ids.compactMap { id in store.drill(id: id).map { PlanBlock(drill: id, minutes: max(8, min(12, $0.minutes))) } }
        return PracticePlan(id: "fault-\(fault.id)", name: "Fix: \(fault.name)", summary: fault.summary, place: "Range", blocks: blocks)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(fault.name).font(.rounded(28, .heavy))
                    Text(fault.summary).font(.rounded(15)).foregroundStyle(Neu.textSecondary)
                    TagPill(text: fault.group.rawValue, accent: true)
                }

                NeuCard {
                    SectionTitle(text: "How to tell")
                    ForEach(fault.signs, id: \.self) { s in
                        Label(s, systemImage: "eye.fill").font(.rounded(14))
                            .labelStyle(TintedIconLabelStyle(tint: Neu.accent))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ForEach(Array(fault.causes.enumerated()), id: \.offset) { i, c in
                    NeuCard {
                        Text("Cause \(i + 1)").font(.rounded(11, .bold)).foregroundStyle(Neu.accent)
                        Text(c.cause).font(.rounded(18, .bold))
                        Text(c.explanation).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(c.drills, id: \.id) { ref in
                            if let d = store.drill(id: ref.id) {
                                NavigationLink { GolfDrillDetailView(drill: d) } label: {
                                    HStack(spacing: 12) {
                                        DrillThumb(drill: d)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                Text(d.name).font(.rounded(14, .bold)).foregroundStyle(Neu.text)
                                                if d.camera != nil { Image(systemName: "camera.fill").font(.system(size: 9)).foregroundStyle(Neu.accent) }
                                            }
                                            Text(ref.why).font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Neu.textSecondary)
                                    }
                                    .padding(10).neuInset(radius: 14)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                NeuCard {
                    SectionTitle(text: "Practice session for this fault")
                    let plan = fixPlan
                    Text("\(drillCount(plan.blocks.count)) · \(plan.minutes) min").font(.rounded(14, .semibold))
                    ForEach(plan.blocks) { b in
                        Text("• " + (store.drill(id: b.drill)?.name ?? b.drill)).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                    }
                    Button { running = RunnablePlan(plan: plan) } label: {
                        Label("Start this session", systemImage: "play.fill").font(.rounded(16, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Fault finder")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $running) { SessionRunnerView(run: $0) }
    }
}

/// Small diagram thumbnail.
struct DrillThumb: View {
    let drill: GolfDrill
    var width: CGFloat = 56
    var body: some View {
        DrillDiagramView(diagram: drill.diagram, showsLabels: false)
            .frame(width: 200, height: 152)
            .scaleEffect(width / 200)
            .frame(width: width, height: width * 0.76)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}
