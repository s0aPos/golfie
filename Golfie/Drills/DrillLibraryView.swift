import SwiftUI
import SwiftData

/// Saved (starred) drills, stored as a comma-separated list of ids.
enum SavedDrills {
    static let key = "drills.saved"
    static func ids(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func toggle(_ id: String, in raw: String) -> String {
        var s = ids(raw)
        if s.contains(id) { s.remove(id) } else { s.insert(id) }
        return s.sorted().joined(separator: ",")
    }
}

struct DrillLibraryView: View {
    var header: AnyView? = nil
    @State private var group: DrillGroup?
    @State private var focus: DrillFocus?
    @State private var search = ""
    @State private var savedOnly = false
    @State private var cameraOnly = false
    @AppStorage(SavedDrills.key) private var savedRaw = ""
    @Query(sort: \DrillLog.date, order: .reverse) private var logs: [DrillLog]

    /// Most recent session per drill.
    private var lastLogs: [String: DrillLog] {
        var out: [String: DrillLog] = [:]
        for l in logs where out[l.drillID] == nil { out[l.drillID] = l }
        return out
    }

    private var filtered: [GolfDrill] {
        let saved = SavedDrills.ids(savedRaw)
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return GolfDrillCatalog.all.filter { d in
            (group == nil || d.group == group) &&
            (focus == nil || d.focus.contains(focus!)) &&
            (!savedOnly || saved.contains(d.id)) &&
            (!cameraOnly || d.camera != nil) &&
            (q.isEmpty || d.name.lowercased().contains(q) || d.summary.lowercased().contains(q)
                || d.equipment.joined(separator: " ").lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let header { header }

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Neu.textSecondary)
                    TextField("Search drills or equipment", text: $search)
                        .font(.rounded(15)).autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neu.textSecondary) }
                            .accessibilityLabel("Clear search")
                    }
                }
                .padding(14).neuInset(radius: 14)

                chipRow {
                    chip("All", selected: group == nil && !savedOnly && !cameraOnly) { group = nil; savedOnly = false; cameraOnly = false }
                    chip("★ Saved", selected: savedOnly) { savedOnly.toggle() }
                    chip("📷 Camera", selected: cameraOnly) { cameraOnly.toggle() }
                    ForEach(DrillGroup.allCases) { g in
                        chip(g.rawValue, selected: group == g) { group = group == g ? nil : g }
                    }
                }
                chipRow {
                    ForEach(DrillFocus.allCases) { f in
                        chip(f.rawValue, selected: focus == f, small: true) { focus = focus == f ? nil : f }
                    }
                }

                Text("\(filtered.count) drill\(filtered.count == 1 ? "" : "s")")
                    .font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)

                if filtered.isEmpty {
                    NeuCard {
                        Text("No drills match").font(.rounded(17, .bold))
                        NeuNote(savedOnly ? "Star drills from their page to save them here." : "Try clearing a filter or the search.")
                    }
                }

                LazyVStack(spacing: 14) {
                    let last = lastLogs
                    ForEach(filtered) { d in
                        NavigationLink { GolfDrillDetailView(drill: d) } label: {
                            DrillRow(drill: d, saved: SavedDrills.ids(savedRaw).contains(d.id), last: last[d.id])
                        }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .neuScreen()
    }

    private func chipRow<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) { content() }.padding(.vertical, 6).padding(.horizontal, 4)
        }
        .padding(.horizontal, -4)
    }

    private func chip(_ title: String, selected: Bool, small: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.rounded(small ? 12 : 14, .semibold))
                .padding(.horizontal, small ? 12 : 14).padding(.vertical, small ? 8 : 10)
                .foregroundStyle(selected ? Neu.accent : Neu.text)
                .modifier(LibraryChipSurface(selected: selected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LibraryChipSurface: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: 12) } else { content.neuRaised(radius: 12, depth: 3) }
    }
}

struct DrillRow: View {
    let drill: GolfDrill
    var saved: Bool
    var last: DrillLog? = nil

    var body: some View {
        HStack(spacing: 14) {
            // Draw at a mid size and shrink, so symbols keep the same proportions as the full diagram.
            DrillDiagramView(diagram: drill.diagram, showsLabels: false)
                .frame(width: 200, height: 152)
                .scaleEffect(84.0 / 200.0)
                .frame(width: 84, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(4).neuInset(radius: 15)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(drill.name).font(.rounded(16, .bold)).lineLimit(1)
                    if saved { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(.yellow) }
                    if drill.camera != nil {
                        Image(systemName: "camera.fill").font(.system(size: 10)).foregroundStyle(Neu.accent)
                            .accessibilityLabel("Camera supported")
                    }
                }
                if let last {
                    Label("Last: \(DrillProgressSummary.resultText(last, drill.scoring(for: last.level))) · \(last.date.formatted(.relative(presentation: .named)))",
                          systemImage: "checkmark.circle.fill")
                        .font(.rounded(11, .semibold)).foregroundStyle(Neu.positive).lineLimit(1)
                } else {
                    Text(drill.summary).font(.rounded(12)).foregroundStyle(Neu.textSecondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    TagPill(text: drill.group.rawValue, accent: true)
                    TagPill(text: drill.focus.first?.rawValue ?? "")
                    Spacer(minLength: 0)
                    LevelStars(level: drill.level)
                }
            }
        }
        .padding(12)
        .neuRaised(radius: 20, depth: 5)
        .accessibilityElement(children: .combine)
    }
}

struct TagPill: View {
    var text: String
    var accent = false
    var body: some View {
        Text(text).font(.rounded(10, .bold)).lineLimit(1)
            .foregroundStyle(accent ? Neu.accent : Neu.textSecondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .neuInset(radius: 8)
    }
}

struct LevelStars: View {
    var level: Int
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<3) { i in
                Image(systemName: i < level ? "star.fill" : "star").font(.system(size: 9)).foregroundStyle(.yellow)
            }
        }
        .accessibilityLabel(["Beginner", "Intermediate", "Advanced"][max(0, min(2, level - 1))])
    }
}

struct AccentIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon.foregroundStyle(Neu.accent)
            configuration.title
        }
    }
}

/// Wrapping row of tag pills.
struct FlowTags: View {
    var tags: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { pills }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { ForEach(Array(tags.prefix(3).enumerated()), id: \.offset) { i, t in TagPill(text: t, accent: i == 0) } }
                HStack(spacing: 6) { ForEach(Array(tags.dropFirst(3)), id: \.self) { TagPill(text: $0) } }
            }
        }
    }
    private var pills: some View {
        ForEach(Array(tags.enumerated()), id: \.offset) { i, t in TagPill(text: t, accent: i == 0) }
    }
}

/// Shows only the symbols that appear in this diagram.
struct DiagramLegend: View {
    let diagram: DrillDiagram

    private var items: [(String, AnyView)] {
        var seen: [String: AnyView] = [:]
        var order: [String] = []
        func add(_ k: String, _ v: some View) { if seen[k] == nil { seen[k] = AnyView(v); order.append(k) } }
        for e in diagram.elements {
            switch e {
            case .golfer: add("Your feet", RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.82)).frame(width: 7, height: 11))
            case .ball: add("Ball", Circle().fill(.white).frame(width: 10))
            case .tee, .ring: add("Tee", Circle().fill(Color(red: 1, green: 0.85, blue: 0.35)).frame(width: 8))
            case .stick: add("Alignment stick", Capsule().fill(Color(red: 1, green: 0.55, blue: 0.15)).frame(width: 18, height: 4))
            case .towel: add("Towel", RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.93)).frame(width: 16, height: 9))
            case .headcover: add("Headcover", RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.55, green: 0.2, blue: 0.25)).frame(width: 14, height: 10))
            case .zone: add("Landing zone", Circle().stroke(Neu.accent, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 12))
            case .path: add("Ball / club path", Capsule().fill(Neu.accent).frame(width: 16, height: 2))
            case .line: add("Line", Capsule().fill(.white.opacity(0.8)).frame(width: 16, height: 2))
            case .coin: add("Coin", Circle().fill(Color(red: 0.95, green: 0.78, blue: 0.3)).frame(width: 9))
            case .hole, .flag: add("Hole", Circle().fill(.black).overlay(Circle().stroke(.white.opacity(0.4))).frame(width: 10))
            case .chair: add("Chair", RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.45)).frame(width: 10, height: 13))
            case .label: break
            }
        }
        return order.map { ($0, seen[$0]!) }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.0) { item in
                HStack(spacing: 6) {
                    item.1.frame(width: 18, height: 12)
                    Text(item.0).font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
