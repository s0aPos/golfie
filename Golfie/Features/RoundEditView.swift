import SwiftUI
import SwiftData

/// Edit any round after the fact: details, pars/yardages, and every shot. Saves only on "Save".
struct RoundEditView: View {
    let round: Round
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0

    @State private var draft: RoundDraft
    @State private var original: RoundDraft
    @State private var confirmDiscard = false
    @State private var error: String?

    init(round: Round) {
        self.round = round
        let d = RoundDraft(round)
        _draft = State(initialValue: d)
        _original = State(initialValue: d)
    }

    private var hcp: Double { mode == "handicap" ? handicap : 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    NeuCard {
                        SectionTitle(text: "Round")
                        TextField("Course name", text: $draft.courseName)
                            .font(.rounded(16, .semibold)).padding(12).neuInset(radius: 12)
                        DatePicker("Date", selection: $draft.date, displayedComponents: [.date, .hourAndMinute])
                            .font(.rounded(15, .medium))
                        NeuRow(title: "Finished") { Toggle("", isOn: $draft.finished).labelsHidden() }
                        NeuNote(draft.finished ? "Finished rounds count toward stats and trends."
                                               : "Unfinished rounds show a Resume card on Home so you can keep logging.")
                        TextField("Notes", text: $draft.notes, axis: .vertical)
                            .lineLimit(2...5).font(.rounded(14)).padding(12).neuInset(radius: 12)
                    }

                    summaryCard

                    VStack(spacing: 10) {
                        HStack { SectionTitle(text: "Holes · tap to edit"); Spacer() }
                        ForEach(1...draft.holes.count, id: \.self) { h in
                            NavigationLink { HoleEditView(draft: $draft, hole: h) } label: { holeRow(h) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .neuScreen()
            .navigationTitle("Edit round")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { if draft == original { dismiss() } else { confirmDiscard = true } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save", action: save).fontWeight(.bold).disabled(draft == original)
                }
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
            .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
        .interactiveDismissDisabled(draft != original)
        .presentationBackground(Neu.base)
    }

    private var summaryCard: some View {
        let shots = draft.allShotData
        let stats = RoundStats.compute(shots: shots, pars: draft.pars)
        let sg = StrokesGained.evaluate(shots, handicap: hcp)
        let before = StrokesGained.evaluate(original.allShotData, handicap: hcp).total
        return NeuCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(stats.strokes) (\(scoreToPar(stats.strokes - stats.par)))").font(.rounded(22, .heavy))
                    Text("\(stats.completed.count) of \(draft.holes.count) holes complete").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Neu.sgText(sg.total)).font(.rounded(22, .heavy)).foregroundStyle(Neu.sgColor(sg.total))
                    if draft != original, abs(sg.total - before) > 0.005 {
                        Text("was \(Neu.sgText(before))").font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                    } else {
                        Text("SG total").font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                    }
                }
            }
        }
    }

    private func holeRow(_ h: Int) -> some View {
        let shots = draft.shotData(hole: h)
        let strokes = shots.reduce(0) { $0 + 1 + $1.penalty }
        let par = draft.pars[h - 1]
        let issues = draft.issues(hole: h)
        let changed = draft.holes[h - 1] != original.holes[h - 1] || draft.pars[h - 1] != original.pars[h - 1] || draft.yards[h - 1] != original.yards[h - 1]
        let sg = StrokesGained.evaluate(shots, handicap: hcp).total
        return HStack(spacing: 12) {
            Text("\(h)").font(.rounded(15, .heavy)).frame(width: 34, height: 34).neuInset(radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(shots.last?.holed == true ? "\(strokes) on a par \(par)" : "Par \(par) · \(shots.count) shot\(shots.count == 1 ? "" : "s")")
                        .font(.rounded(14, .bold))
                    if changed { TagPill(text: "edited", accent: true) }
                }
                if let i = issues.first {
                    Label(i, systemImage: "exclamationmark.triangle.fill").font(.rounded(11)).foregroundStyle(.orange)
                } else {
                    Text(shots.map(\.club).joined(separator: " · ")).font(.rounded(11)).foregroundStyle(Neu.textSecondary).lineLimit(1)
                }
            }
            Spacer()
            if !shots.isEmpty {
                Text(Neu.sgText(sg, digits: 1)).font(.rounded(14, .bold)).foregroundStyle(Neu.sgColor(sg))
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(12)
        .neuRaised(radius: 16, depth: 4)
    }

    private func save() {
        do {
            try draft.commit(to: round, in: ctx)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Hole

struct HoleEditView: View {
    @Binding var draft: RoundDraft
    let hole: Int
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0
    @State private var editing: Int?
    @State private var pendingDelete: Int?

    private var hcp: Double { mode == "handicap" ? handicap : 0 }

    var body: some View {
        let shots = draft.shotData(hole: hole)
        ScrollView {
            VStack(spacing: 16) {
                NeuCard {
                    SectionTitle(text: "Hole \(hole)")
                    NeuSegmented(selection: $draft.pars[hole - 1], options: [(3, "Par 3"), (4, "Par 4"), (5, "Par 5")])
                    NeuRow(title: "Yardage from your tee") {
                        HStack(spacing: 4) {
                            TextField("yd", value: $draft.yards[hole - 1], format: .number)
                                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                                .font(.rounded(15, .semibold)).frame(width: 60)
                            Text("yd").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8).neuInset(radius: 10)
                    }
                }

                ForEach(draft.issues(hole: hole), id: \.self) { i in
                    Label(i, systemImage: "exclamationmark.triangle.fill").font(.rounded(13, .semibold)).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                ForEach(Array(shots.enumerated()), id: \.offset) { i, s in
                    VStack(spacing: 6) {
                        Button { editing = i } label: {
                            ShotRow(shot: s, sg: StrokesGained.value(s, handicap: hcp))
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "pencil").font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Neu.textSecondary).padding(6)
                                }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { draft.insertShot(hole: hole, at: i) } label: { Label("Insert shot before", systemImage: "plus") }
                            Button(role: .destructive) { pendingDelete = i } label: { Label("Delete shot", systemImage: "trash") }
                        }
                        .accessibilityHint("Edit this shot")
                    }
                }

                if shots.last?.holed != true {
                    Button { draft.insertShot(hole: hole, at: draft.holes[hole - 1].count) } label: {
                        Label("Add shot", systemImage: "plus").font(.rounded(15, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }

                NeuNote("Tap a shot to change it. Press and hold to insert or delete. Each shot starts where the one before it finished, so later shots update automatically.")
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .neuScreen()
        .navigationTitle("Hole \(hole)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(get: { editing.map { EditIndex(i: $0) } }, set: { editing = $0?.i })) { idx in
            ShotEditSheet(draft: $draft, hole: hole, index: idx.i)
                .presentationDetents([.large])
        }
        .confirmationDialog("Delete shot \((pendingDelete ?? 0) + 1)?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete shot", role: .destructive) {
                if let i = pendingDelete { draft.deleteShot(hole: hole, at: i) }
                pendingDelete = nil
            }
        } message: { Text("The shots after it will start from where the previous shot finished. Nothing is saved until you tap Save.") }
    }
}

private struct EditIndex: Identifiable { let i: Int; var id: Int { i } }

// MARK: - Shot

struct ShotEditSheet: View {
    @Binding var draft: RoundDraft
    let hole: Int
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Club> { $0.enabled }, sort: \Club.sortOrder) private var clubs: [Club]
    @State private var confirmDelete = false

    private enum Result: String, CaseIterable, Identifiable {
        case fairway, rough, sand, recovery, green, holed
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    private var isLast: Bool { index == draft.holes[hole - 1].count - 1 }
    private var shot: Binding<ShotResult> { $draft.holes[hole - 1][index] }
    private var start: ShotData? {
        let d = draft.shotData(hole: hole)
        return index < d.count ? d[index] : nil
    }
    private var clubNames: [String] {
        var names = clubs.map(\.name)
        if index < draft.holes[hole - 1].count, !names.contains(shot.wrappedValue.club) { names.append(shot.wrappedValue.club) }
        return names
    }
    private var result: Result {
        let s = shot.wrappedValue
        return s.holed ? .holed : (Result(rawValue: s.endLie.rawValue) ?? .fairway)
    }

    var body: some View {
        NavigationStack {
            if index < draft.holes[hole - 1].count {
                ScrollView {
                    VStack(spacing: 18) {
                        if let s = start {
                            HStack {
                                Label("From \(s.startLie.label.lowercased()) · \(Int(s.startDist)) \(s.startLie.unit)", systemImage: "location.fill")
                                    .font(.rounded(15, .semibold))
                                Spacer()
                            }
                            .padding(14).neuInset(radius: 14)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Club")
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                                ForEach(clubNames, id: \.self) { c in
                                    NeuChip(title: c, selected: shot.wrappedValue.club == c) { shot.wrappedValue.club = c }
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Result")
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(Result.allCases) { r in
                                    NeuChip(title: r.label, selected: result == r) { pick(r) }
                                }
                            }
                            if result == .holed && !isLast {
                                NeuNote("Marking this holed removes the shots after it.")
                            }
                        }

                        if result != .holed {
                            NeuRow(title: "Distance left") {
                                HStack(spacing: 4) {
                                    TextField("0", value: shot.endDist, format: .number.precision(.fractionLength(0...1)))
                                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                        .font(.rounded(18, .bold)).frame(width: 70)
                                    Text(shot.wrappedValue.endLie.unit).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10).neuInset(radius: 12)
                            }
                        }

                        NeuCard {
                            NeuRow(title: "Penalty strokes") {
                                Stepper("\(shot.wrappedValue.penalty)", value: shot.penalty, in: 0...2).fixedSize()
                            }
                            Text("Miss").font(.rounded(13, .medium)).foregroundStyle(Neu.textSecondary)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                                ForEach(Miss.allCases) { m in
                                    NeuChip(title: m.label, selected: shot.wrappedValue.miss == m, tint: Neu.text) { shot.wrappedValue.miss = m }
                                }
                            }
                        }

                        if let s = start {
                            let sg = StrokesGained.value(s, handicap: BaselineSettings.effectiveHandicap)
                            HStack {
                                Text("Strokes gained on this shot").font(.rounded(14, .medium))
                                Spacer()
                                Text(Neu.sgText(sg)).font(.rounded(18, .heavy)).foregroundStyle(Neu.sgColor(sg))
                            }
                            .padding(14).neuInset(radius: 14)
                        }

                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete shot", systemImage: "trash").font(.rounded(15, .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.negative))
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
                .neuScreen()
                .navigationTitle("Hole \(hole) · Shot \(index + 1)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.bold) } }
                .confirmationDialog("Delete this shot?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete shot", role: .destructive) {
                        dismiss()
                        // Remove after the sheet starts closing so the bound index stays valid while visible.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { draft.deleteShot(hole: hole, at: index) }
                    }
                }
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .presentationBackground(Neu.base)
    }

    private func pick(_ r: Result) {
        if r == .holed {
            draft.setHoled(true, hole: hole, index: index)
            return
        }
        if shot.wrappedValue.holed { draft.setHoled(false, hole: hole, index: index) }
        let wasGreen = shot.wrappedValue.endLie == .green
        shot.wrappedValue.endLie = Lie(rawValue: r.rawValue) ?? .fairway
        // Switching between yards and feet: a fresh, sensible default beats a wrong unit.
        if wasGreen != (r == .green) || shot.wrappedValue.endDist <= 0 {
            shot.wrappedValue.endDist = r == .green ? 15 : 30
        }
    }
}
