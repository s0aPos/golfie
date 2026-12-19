import SwiftUI
import SwiftData

/// The full page for one drill: levels, setup, camera, how-to, feel, mistakes, faults and your history.
struct GolfDrillDetailView: View {
    let drill: GolfDrill
    @AppStorage(SavedDrills.key) private var savedRaw = ""
    @AppStorage private var levelRaw: String
    @State private var logging = false
    @State private var cameraAction: CameraAction?

    init(drill: GolfDrill, level: DrillLevel? = nil) {
        self.drill = drill
        _levelRaw = AppStorage(wrappedValue: level?.rawValue ?? DrillLevel.standard.rawValue, "drillLevel.\(drill.id)")
    }

    private var level: DrillLevel { DrillLevel(rawValue: levelRaw) ?? .standard }
    private var isSaved: Bool { SavedDrills.ids(savedRaw).contains(drill.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                levelCard
                if let cam = drill.camera { cameraCard(cam) }
                setupCard
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    StatTile(title: "Difficulty", value: ["Beginner", "Intermediate", "Advanced"][max(0, min(2, drill.level - 1))])
                    StatTile(title: "Time", value: "\(drill.minutes) min")
                    StatTile(title: "Where", value: drill.place.rawValue)
                }
                DrillHistoryCard(drill: drill, level: level)
                equipmentCard
                textCard("Why it works", drill.why)
                stepsCard
                feelCard
                mistakesCard
                if !drill.tips.isEmpty { tipsCard }
                moveOnCard
                faultsCard
                NeuNote("Instructions assume a right-handed golfer. Left-handers: mirror the diagram.")
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle(drill.group.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $logging) { LogDrillSheet(drill: drill, level: level) }
        .fullScreenCover(item: $cameraAction) { action in
            CameraActionHost(action: action)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { logging = true } label: { Label("Log", systemImage: "plus") }
                    .accessibilityLabel("Log a session")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { savedRaw = SavedDrills.toggle(drill.id, in: savedRaw) } label: {
                    Image(systemName: isSaved ? "star.fill" : "star").foregroundStyle(isSaved ? .yellow : Neu.text)
                }
                .accessibilityLabel(isSaved ? "Remove from saved" : "Save drill")
                .sensoryFeedback(.selection, trigger: isSaved)
            }
        }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(drill.name).font(.rounded(28, .heavy))
            Text(drill.summary).font(.rounded(15)).foregroundStyle(Neu.textSecondary)
            FlowTags(tags: [drill.group.rawValue] + drill.focus.map(\.rawValue) + (drill.camera != nil ? ["Camera"] : []))
        }
    }

    private var levelCard: some View {
        NeuCard {
            SectionTitle(text: "Your level")
            NeuSegmented(selection: Binding(get: { level }, set: { levelRaw = $0.rawValue }),
                         options: DrillLevel.allCases.map { ($0, $0.label) })
            if let p = drill.progression(level) {
                Text(p.name).font(.rounded(17, .bold))
                Text(p.change).font(.rounded(14)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "flag.checkered").foregroundStyle(Neu.accent).padding(.top, 2)
                    Text(p.goal).font(.rounded(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).neuInset(radius: 14)
            } else {
                Text(drill.goal).font(.rounded(15, .semibold))
            }
        }
    }

    private func cameraCard(_ cam: DrillCamera) -> some View {
        NeuCard {
            HStack(spacing: 10) {
                Image(systemName: "camera.fill").foregroundStyle(Neu.accent)
                SectionTitle(text: cameraTitle(cam))
            }
            Text(cameraBlurb(cam)).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let checks = cam.checks, !checks.isEmpty {
                VStack(spacing: 6) {
                    ForEach(checks, id: \.self) { c in
                        HStack {
                            Text(c.metric.label).font(.rounded(13, .medium))
                            Spacer()
                            Text(c.target).font(.rounded(13, .bold).monospacedDigit()).foregroundStyle(Neu.accent)
                        }
                    }
                }
                .padding(10).neuInset(radius: 12)
            }
            switch cam.mode {
            case .pose:
                actionButton("Start camera check", "figure.golf", primary: true) { cameraAction = .live(drill, level) }
                actionButton("Record & review", "video.fill") { cameraAction = .record(drill) }
            case .review:
                actionButton("Count reps with the camera", "figure.golf", primary: true) { cameraAction = .live(drill, level) }
                actionButton("Record & review", "video.fill") { cameraAction = .record(drill) }
            case .putting:
                actionButton("Score with Putting Lab", "circle.dotted.and.circle", primary: true) { cameraAction = .putting(drill, level) }
            }
            if let v = cam.view {
                Label(v.label + " · " + v.setup, systemImage: "iphone")
                    .font(.rounded(11)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cameraTitle(_ cam: DrillCamera) -> String {
        switch cam.mode {
        case .pose: "Camera scores this drill"
        case .review: "Film and review"
        case .putting: "Putting Lab scores this drill"
        }
    }

    private func cameraBlurb(_ cam: DrillCamera) -> String {
        switch cam.mode {
        case .pose: cam.note ?? "The camera tracks your body on every swing and counts a rep as made when it passes these checks."
        case .review: "The camera counts your reps and measures your body; you decide if each rep was good. " + (cam.note ?? "")
        case .putting: cam.note ?? "The Putting Lab measures each stroke and scores it for you."
        }
    }

    private func actionButton(_ title: String, _ icon: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.rounded(15, .bold))
                .frame(maxWidth: .infinity).padding(.vertical, 13)
        }
        .buttonStyle(NeuButtonStyle(tint: primary ? Neu.accent : Neu.text))
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Setup")
            DrillDiagramView(diagram: drill.diagram)
                .aspectRatio(1.45, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(6).neuInset(radius: 20)
            DiagramLegend(diagram: drill.diagram)
        }
    }

    private var equipmentCard: some View {
        NeuCard {
            SectionTitle(text: "What you need")
            ForEach(drill.equipment, id: \.self) { e in
                Label(e, systemImage: "checkmark.circle.fill").font(.rounded(14, .medium))
                    .foregroundStyle(Neu.text).labelStyle(AccentIconLabelStyle())
            }
        }
    }

    private func textCard(_ title: String, _ text: String) -> some View {
        NeuCard {
            SectionTitle(text: title)
            Text(text).font(.rounded(14)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var stepsCard: some View {
        NeuCard {
            SectionTitle(text: "How to do it")
            ForEach(Array(drill.steps.enumerated()), id: \.offset) { i, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(i + 1)").font(.rounded(14, .heavy)).foregroundStyle(Neu.accent)
                        .frame(width: 30, height: 30).neuInset(radius: 10)
                    Text(step).font(.rounded(14)).fixedSize(horizontal: false, vertical: true).padding(.top, 5)
                }
            }
        }
    }

    private var feelCard: some View {
        NeuCard {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Neu.accent)
                SectionTitle(text: "What good feels like")
            }
            Text(drill.feel).font(.rounded(14)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var mistakesCard: some View {
        NeuCard {
            SectionTitle(text: "Common mistakes")
            ForEach(drill.mistakes, id: \.self) { m in
                VStack(alignment: .leading, spacing: 6) {
                    Label(m.mistake, systemImage: "xmark.circle.fill")
                        .font(.rounded(14, .semibold)).foregroundStyle(Neu.text)
                        .labelStyle(TintedIconLabelStyle(tint: Neu.negative))
                    Label(m.fix, systemImage: "checkmark.circle.fill")
                        .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                        .labelStyle(TintedIconLabelStyle(tint: Neu.positive))
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).neuInset(radius: 14)
            }
        }
    }

    private var tipsCard: some View {
        NeuCard {
            SectionTitle(text: "Tips")
            ForEach(drill.tips, id: \.self) { t in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lightbulb.fill").font(.system(size: 13)).foregroundStyle(.yellow).padding(.top, 2)
                    Text(t).font(.rounded(13)).foregroundStyle(Neu.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var moveOnCard: some View {
        NeuCard {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.right.circle.fill").foregroundStyle(Neu.accent)
                SectionTitle(text: "Move on when")
            }
            Text(drill.moveOnWhen).font(.rounded(14)).fixedSize(horizontal: false, vertical: true)
            if level != .harder {
                Button {
                    levelRaw = (level == .easier ? DrillLevel.standard : .harder).rawValue
                } label: {
                    Text("I'm ready: go to \(level == .easier ? "Standard" : "Harder")").font(.rounded(14, .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                }
                .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.accent))
            }
        }
    }

    @ViewBuilder private var faultsCard: some View {
        let faults = DrillStore.shared.faults(fixedBy: drill.id)
        if !faults.isEmpty {
            NeuCard {
                SectionTitle(text: "Helps fix")
                ForEach(faults) { f in
                    NavigationLink { FaultDetailView(fault: f) } label: {
                        HStack {
                            Image(systemName: f.group.icon).foregroundStyle(Neu.accent).frame(width: 22)
                            Text(f.name).font(.rounded(14, .semibold)).foregroundStyle(Neu.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Neu.textSecondary)
                        }
                        .padding(12).neuInset(radius: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct TintedIconLabelStyle: LabelStyle {
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .top, spacing: 8) {
            configuration.icon.foregroundStyle(tint).padding(.top, 1)
            configuration.title
        }
    }
}

/// What the camera should open for a drill.
enum CameraAction: Identifiable, Hashable {
    case live(GolfDrill, DrillLevel)
    case record(GolfDrill?)
    case putting(GolfDrill, DrillLevel)

    var id: String {
        switch self {
        case .live(let d, let l): "live-\(d.id)-\(l.rawValue)"
        case .record(let d): "record-\(d?.id ?? "free")"
        case .putting(let d, let l): "putting-\(d.id)-\(l.rawValue)"
        }
    }
}
