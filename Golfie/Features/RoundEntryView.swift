import SwiftUI
import SwiftData

/// Fast, one-handed shot logging: club → result → distance → Log.
struct RoundEntryView: View {
    @Bindable var round: Round
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Club> { $0.enabled }, sort: \Club.sortOrder) private var clubs: [Club]

    enum Result: String, CaseIterable, Identifiable {
        case fairway, rough, sand, recovery, green, holed
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var lie: Lie? { Lie(rawValue: rawValue) }
    }

    @State private var hole = 1
    @State private var club = "Driver"
    @State private var result: Result?
    @State private var distance = ""
    @State private var penalty = 0
    @State private var miss: Miss = .none
    @State private var showExtras = false
    @State private var confirmFinish = false

    private var par: Int { round.pars[hole - 1] }
    private var holeShots: [Shot] { round.shots(onHole: hole) }
    private var holeDone: Bool { holeShots.last?.holed == true }
    private var start: (lie: Lie, dist: Double) {
        if let last = holeShots.last, !last.holed { return (last.endLie, last.endDist) }
        return (.tee, Double(round.yards[hole - 1]))
    }
    private var resultOptions: [Result] {
        start.lie == .green ? [.green, .holed] : Result.allCases
    }
    private var distanceUnit: String { (result?.lie ?? .fairway).unit }
    private var canLog: Bool {
        guard let result else { return false }
        if result == .holed { return true }
        return (Double(distance) ?? 0) > 0
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 20) {
                        header
                        if holeDone { holeSummary } else { entry }
                        shotList
                    }
                    .padding(20)
                }
                .onChange(of: result) { _, new in
                    guard let new, new != .holed else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("keypad", anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) { if !holeDone { logButton } }
            .neuScreen()
            .navigationTitle(round.courseName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Finish") { confirmFinish = true }.fontWeight(.bold)
                }
            }
            .confirmationDialog("Finish this round?", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Finish round") {
                    round.finished = true
                    try? ctx.save()
                    dismiss()
                }
            } message: {
                Text("Only completed holes count toward stats.")
            }
            .onAppear(perform: initialHole)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            Button { goTo(hole - 1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .buttonStyle(NeuButtonStyle(radius: 22)).disabled(hole == 1).opacity(hole == 1 ? 0.4 : 1)
            VStack(spacing: 2) {
                Text("Hole \(hole)").font(.rounded(26, .heavy))
                Text("Par \(par) · \(round.yards[hole - 1]) yd · \(holeScoreText)")
                    .font(.rounded(13, .medium)).foregroundStyle(Neu.textSecondary)
            }
            .frame(maxWidth: .infinity)
            Button { goTo(hole + 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .buttonStyle(NeuButtonStyle(radius: 22)).disabled(hole == round.holeCount)
                .opacity(hole == round.holeCount ? 0.4 : 1)
        }
    }

    private var holeScoreText: String {
        let strokes = holeShots.reduce(0) { $0 + 1 + $1.penalty }
        return holeDone ? "\(strokes) (\(scoreToPar(strokes - par)))" : "\(strokes) so far"
    }

    // MARK: Entry

    private var entry: some View {
        VStack(spacing: 18) {
            HStack {
                Label("\(start.lie.label) · \(Int(start.dist)) \(start.lie.unit)",
                      systemImage: start.lie == .green ? "circle.circle" : "location.fill")
                    .font(.rounded(15, .semibold))
                Spacer()
                Text("Shot \(holeShots.count + 1)").font(.rounded(13, .semibold)).foregroundStyle(Neu.textSecondary)
            }
            .padding(14).neuInset(radius: 14)

            if start.lie != .green {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Club")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(clubs.filter { $0.name != "Putter" }) { c in
                            NeuChip(title: c.name, selected: club == c.name) { club = c.name }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Result")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(resultOptions) { r in
                        NeuChip(title: r == .green && start.lie == .green ? "Missed" : r.label,
                                selected: result == r) {
                            result = r
                            if r == .holed { distance = "" }
                        }
                    }
                }
            }

            if let result, result != .holed {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Distance left (\(distanceUnit))")
                    Keypad(value: $distance)
                }
                .id("keypad")
            }

            DisclosureGroup(isExpanded: $showExtras) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Penalty strokes").font(.rounded(15, .medium))
                        Spacer()
                        Stepper("\(penalty)", value: $penalty, in: 0...2).fixedSize()
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(Miss.allCases) { m in
                            NeuChip(title: m.label, selected: miss == m, tint: Neu.text) { miss = m }
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                Text(extrasSummary).font(.rounded(14, .semibold)).foregroundStyle(Neu.textSecondary)
            }
            .padding(14).neuRaised(radius: 16, depth: 3)
        }
    }

    /// Pinned to the bottom so it's always reachable without scrolling.
    private var logButton: some View {
        Button(action: logShot) {
            Text(result == .holed ? "Holed! Next hole" : logLabel)
                .font(.rounded(18, .bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
        }
        .buttonStyle(NeuButtonStyle(radius: 18, tint: Neu.accent))
        .disabled(!canLog).opacity(canLog ? 1 : 0.45)
        .sensoryFeedback(.success, trigger: round.shots.count)
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
        .background(Neu.base.ignoresSafeArea())
    }

    private var logLabel: String {
        guard let result, let d = Double(distance), d > 0 else { return "Log shot" }
        return "Log · \(result.label) \(distance) \(distanceUnit)"
    }

    private var extrasSummary: String {
        var parts: [String] = []
        if penalty > 0 { parts.append("\(penalty) penalty") }
        if miss != .none { parts.append("Miss \(miss.label.lowercased())") }
        return parts.isEmpty ? "Penalty / miss direction" : parts.joined(separator: " · ")
    }

    private var holeSummary: some View {
        let sg = StrokesGained.evaluate(holeShots.map(\.data), handicap: BaselineSettings.effectiveHandicap)
        return NeuCard {
            HStack {
                Text("Hole complete").font(.rounded(18, .bold))
                Spacer()
                Text(Neu.sgText(sg.total)).font(.rounded(22, .heavy)).foregroundStyle(Neu.sgColor(sg.total))
            }
            HStack(spacing: 12) {
                Button { undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward").font(.rounded(15, .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(NeuButtonStyle())
                if hole < round.holeCount {
                    Button { goTo(hole + 1) } label: {
                        Label("Next hole", systemImage: "arrow.right").font(.rounded(15, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                } else {
                    Button { confirmFinish = true } label: {
                        Label("Finish", systemImage: "flag.checkered").font(.rounded(15, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }
            }
        }
    }

    private var shotList: some View {
        let hcp = BaselineSettings.effectiveHandicap
        return VStack(alignment: .leading, spacing: 10) {
            if !holeShots.isEmpty {
                HStack {
                    SectionTitle(text: "This hole")
                    Spacer()
                    if !holeDone {
                        Button("Undo last", action: undo).font(.rounded(13, .semibold))
                    }
                }
                ForEach(holeShots) { s in
                    ShotRow(shot: s.data, sg: StrokesGained.value(s.data, handicap: hcp))
                }
            }
        }
    }

    // MARK: Actions

    private func initialHole() {
        let firstOpen = (1...round.holeCount).first { round.shots(onHole: $0).last?.holed != true }
        goTo(firstOpen ?? round.holeCount)
    }

    private func goTo(_ h: Int) {
        hole = min(max(1, h), round.holeCount)
        resetDraft()
    }

    private func resetDraft() {
        result = nil
        distance = ""
        penalty = 0
        miss = .none
        showExtras = false
        let s = start
        if s.lie == .green { club = "Putter" }
        else if s.lie == .tee { club = par == 3 ? (clubs.first { $0.name.contains("Iron") }?.name ?? "7 Iron") : (clubs.first?.name ?? "Driver") }
        else if club == "Putter" || club == clubs.first?.name { club = "PW" }
        if start.lie == .green { result = nil }
    }

    private func logShot() {
        guard let result else { return }
        let s = start
        let holed = result == .holed
        let endLie: Lie = holed ? .green : (result.lie ?? .fairway)
        let shot = Shot(hole: hole, order: holeShots.count + 1, par: par,
                        club: s.lie == .green ? "Putter" : club,
                        startLie: s.lie, startDist: s.dist,
                        endLie: endLie, endDist: holed ? 0 : (Double(distance) ?? 0),
                        penalty: penalty, miss: miss, holed: holed)
        ctx.insert(shot)
        shot.round = round
        try? ctx.save()
        if holed && hole < round.holeCount {
            goTo(hole + 1)
        } else {
            resetDraft()
        }
    }

    private func undo() {
        guard let last = holeShots.last else { return }
        ctx.delete(last)
        try? ctx.save()
        resetDraft()
    }
}

struct ShotRow: View {
    var shot: ShotData
    var sg: Double
    var body: some View {
        HStack(spacing: 12) {
            Text("\(shot.order)").font(.rounded(14, .bold)).frame(width: 30, height: 30).neuInset(radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(shot.club).font(.rounded(15, .semibold))
                Text("\(shot.startLie.label) \(Int(shot.startDist))\(shot.startLie.unit) → \(shot.holed ? "Holed" : "\(shot.endLie.label) \(Int(shot.endDist))\(shot.endLie.unit)")\(shot.penalty > 0 ? " · +\(shot.penalty) pen" : "")")
                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            Text(Neu.sgText(sg)).font(.rounded(15, .bold)).foregroundStyle(Neu.sgColor(sg))
        }
        .padding(12)
        .neuRaised(radius: 14, depth: 3)
    }
}

/// Neumorphic numeric keypad with quick presets.
struct Keypad: View {
    @Binding var value: String
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"]

    var body: some View {
        VStack(spacing: 10) {
            Text(value.isEmpty ? "—" : value)
                .font(.rounded(30, .heavy))
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .neuInset(radius: 14)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(keys, id: \.self) { k in
                    Button { tap(k) } label: {
                        Text(k).font(.rounded(22, .semibold)).frame(maxWidth: .infinity).frame(height: 50)
                    }
                    .buttonStyle(NeuButtonStyle(radius: 14))
                }
            }
        }
    }

    private func tap(_ k: String) {
        switch k {
        case "⌫": if !value.isEmpty { value.removeLast() }
        case ".": if !value.contains(".") { value += value.isEmpty ? "0." : "." }
        default: if value.count < 5 { value += k }
        }
    }
}
