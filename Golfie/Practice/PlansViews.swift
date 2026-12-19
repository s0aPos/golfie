import SwiftUI
import SwiftData

/// Drills tab: library, fault finder, and plans & programs.
struct DrillsTabView: View {
    enum Section: String, CaseIterable { case library = "Library", faults = "Fault finder", plans = "Plans" }
    var startPlan: (RunnablePlan) -> Void
    @AppStorage("drills.section") private var sectionRaw = Section.library.rawValue
    private var section: Section {
        get { Section(rawValue: sectionRaw) ?? .library }
    }
    private var sectionBinding: Binding<Section> {
        Binding(get: { Section(rawValue: sectionRaw) ?? .library }, set: { sectionRaw = $0.rawValue })
    }

    var body: some View {
        NavigationStack {
            Group {
                switch section {
                case .library: DrillLibraryView(header: AnyView(picker))
                case .faults: scroll { FaultFinderView() }
                case .plans: scroll { PlansListView(startPlan: startPlan) }
                }
            }
            .navigationTitle("Drills")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var picker: some View {
        NeuSegmented(selection: sectionBinding, options: Section.allCases.map { ($0, $0.rawValue) })
    }

    private func scroll<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { picker; c() }.padding(20)
        }
        .neuScreen()
    }
}

// MARK: - Plans and programs list

struct PlansListView: View {
    var startPlan: (RunnablePlan) -> Void
    @Environment(DrillStore.self) private var store
    @Query(sort: \CustomPlan.createdAt, order: .reverse) private var custom: [CustomPlan]
    @Query private var enrollments: [ProgramEnrollment]
    @State private var building = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionTitle(text: "Programs")
            ForEach(store.programs) { p in
                NavigationLink { ProgramDetailView(program: p, startPlan: startPlan) } label: {
                    ProgramRow(program: p, enrollment: enrollments.first { $0.programID == p.id && $0.active })
                }
                .buttonStyle(.plain)
            }

            HStack {
                SectionTitle(text: "Your plans")
                Spacer()
                Button { building = true } label: { Label("New plan", systemImage: "plus").font(.rounded(13, .bold)) }
                    .foregroundStyle(Neu.accent)
            }
            if custom.isEmpty {
                NeuNote("Build your own session from any drills, levels and times.")
            }
            ForEach(custom) { c in
                NavigationLink { PlanDetailView(plan: c.asPlan, custom: c, startPlan: startPlan) } label: { PlanRow(plan: c.asPlan) }
                    .buttonStyle(.plain)
            }

            SectionTitle(text: "Ready-made sessions")
            ForEach(store.plans) { p in
                NavigationLink { PlanDetailView(plan: p, startPlan: startPlan) } label: { PlanRow(plan: p) }
                    .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $building) { PlanBuilderView() }
    }
}

struct PlanRow: View {
    let plan: PracticePlan
    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text("\(plan.minutes)").font(.rounded(18, .heavy)).foregroundStyle(Neu.accent)
                Text("min").font(.rounded(10, .semibold)).foregroundStyle(Neu.textSecondary)
            }
            .frame(width: 52, height: 52).neuInset(radius: 14)
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.name).font(.rounded(16, .bold))
                Text("\(drillCount(plan.blocks.count)) · \(plan.place)").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(12).neuRaised(radius: 18, depth: 5)
        .accessibilityElement(children: .combine)
    }
}

struct ProgramRow: View {
    let program: PracticeProgram
    var enrollment: ProgramEnrollment?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(program.name).font(.rounded(17, .bold))
                    Text("\(program.weeks.count) weeks · \(program.sessionCount) sessions · \(program.level)")
                        .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
                Spacer()
                if enrollment != nil { TagPill(text: "Active", accent: true) }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Neu.textSecondary)
            }
            if let e = enrollment {
                ProgressView(value: e.progress(in: program)).tint(Neu.accent)
            } else {
                Text(program.summary).font(.rounded(12)).foregroundStyle(Neu.textSecondary).lineLimit(2)
            }
        }
        .padding(14).neuRaised(radius: 18, depth: 5)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Plan detail

struct PlanDetailView: View {
    let plan: PracticePlan
    var custom: CustomPlan? = nil
    var startPlan: (RunnablePlan) -> Void
    @Environment(DrillStore.self) private var store
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.name).font(.rounded(28, .heavy))
                    Text(plan.summary).font(.rounded(15)).foregroundStyle(Neu.textSecondary)
                }
                HStack(spacing: 10) {
                    StatTile(title: "Time", value: "\(plan.minutes) min")
                    StatTile(title: "Drills", value: "\(plan.blocks.count)")
                    StatTile(title: "Where", value: plan.place)
                }
                Button { startPlan(RunnablePlan(plan: plan)) } label: {
                    Label("Start session", systemImage: "play.fill").font(.rounded(17, .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                }
                .buttonStyle(NeuButtonStyle(tint: Neu.accent))

                ForEach(Array(plan.blocks.enumerated()), id: \.offset) { i, b in
                    if let d = store.drill(id: b.drill) {
                        NavigationLink { GolfDrillDetailView(drill: d, level: b.level) } label: {
                            HStack(spacing: 12) {
                                Text("\(i + 1)").font(.rounded(14, .heavy)).foregroundStyle(Neu.accent)
                                    .frame(width: 28, height: 28).neuInset(radius: 9)
                                DrillThumb(drill: d)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(d.name).font(.rounded(15, .bold)).foregroundStyle(Neu.text)
                                    Text("\(b.minutes) min · \(b.level.label)" + (d.camera != nil ? " · 📷" : ""))
                                        .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                    if let n = b.note { Text(n).font(.rounded(11)).foregroundStyle(Neu.textSecondary).lineLimit(2) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10).neuRaised(radius: 16, depth: 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if custom == nil {
                    Button { duplicate() } label: {
                        Label("Copy to my plans to edit", systemImage: "doc.on.doc").font(.rounded(14, .semibold))
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(NeuButtonStyle())
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if custom != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Delete plan")
                }
            }
        }
        .sheet(isPresented: $editing) { PlanBuilderView(existing: custom) }
        .confirmationDialog("Delete this plan?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete plan", role: .destructive) {
                if let c = custom { ctx.delete(c); try? ctx.save(); dismiss() }
            }
        } message: { Text("Sessions you already practiced stay in your history.") }
    }

    private func duplicate() {
        ctx.insert(CustomPlan(name: plan.name + " (mine)", blocks: plan.blocks.map { PlanBlock(drill: $0.drill, level: $0.level, minutes: $0.minutes, note: $0.note) }))
        try? ctx.save()
    }
}

// MARK: - Builder

struct PlanBuilderView: View {
    var existing: CustomPlan? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @Environment(DrillStore.self) private var store
    @State private var name = ""
    @State private var blocks: [PlanBlock] = []
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Plan name", text: $name).font(.rounded(16, .semibold))
                } footer: {
                    Text("\(drillCount(blocks.count)) · \(blocks.reduce(0) { $0 + $1.minutes }) min")
                }
                Section("Drills") {
                    ForEach($blocks) { $b in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.drill(id: b.drill)?.name ?? b.drill).font(.rounded(15, .bold))
                            HStack {
                                Picker("Level", selection: $b.level) {
                                    ForEach(DrillLevel.allCases) { Text($0.label).tag($0) }
                                }
                                .pickerStyle(.segmented)
                                Stepper("\(b.minutes) min", value: $b.minutes, in: 2...60).font(.rounded(13)).fixedSize()
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { blocks.remove(atOffsets: $0) }
                    .onMove { blocks.move(fromOffsets: $0, toOffset: $1) }
                    Button { picking = true } label: { Label("Add drill", systemImage: "plus.circle.fill") }
                        .foregroundStyle(Neu.accent)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Neu.base)
            .environment(\.editMode, .constant(.active))
            .navigationTitle(existing == nil ? "New plan" : "Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(blocks.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $picking) {
                DrillPickerView { d in blocks.append(PlanBlock(drill: d.id, minutes: d.minutes)) }
            }
            .onAppear {
                if let e = existing, blocks.isEmpty { name = e.name; blocks = e.blocks }
            }
        }
        .presentationBackground(Neu.base)
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let e = existing { e.name = n; e.blocks = blocks } else { ctx.insert(CustomPlan(name: n, blocks: blocks)) }
        try? ctx.save()
        dismiss()
    }
}

/// Searchable list for picking a drill.
struct DrillPickerView: View {
    var onPick: (GolfDrill) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(DrillStore.self) private var store
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(DrillGroup.allCases) { g in
                    let ds = store.drills.filter { $0.group == g && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
                    if !ds.isEmpty {
                        Section(g.rawValue) {
                            ForEach(ds) { d in
                                Button { onPick(d); dismiss() } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(d.name).font(.rounded(15, .semibold)).foregroundStyle(Neu.text)
                                            Text("\(d.minutes) min · \(d.place.rawValue)").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                        }
                                        Spacer()
                                        if d.camera != nil { Image(systemName: "camera.fill").font(.system(size: 11)).foregroundStyle(Neu.accent) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search drills")
            .scrollContentBackground(.hidden)
            .background(Neu.base)
            .navigationTitle("Add a drill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationBackground(Neu.base)
    }
}

// MARK: - Program

struct ProgramDetailView: View {
    let program: PracticeProgram
    var startPlan: (RunnablePlan) -> Void
    @Environment(DrillStore.self) private var store
    @Environment(\.modelContext) private var ctx
    @Query private var enrollments: [ProgramEnrollment]
    @State private var confirmLeave = false

    private var enrollment: ProgramEnrollment? { enrollments.first { $0.programID == program.id && $0.active } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(program.name).font(.rounded(28, .heavy))
                    Text(program.summary).font(.rounded(15)).foregroundStyle(Neu.textSecondary)
                }
                HStack(spacing: 10) {
                    StatTile(title: "Weeks", value: "\(program.weeks.count)")
                    StatTile(title: "Sessions", value: "\(program.sessionCount)")
                    StatTile(title: "Level", value: program.level)
                }

                if let e = enrollment {
                    NeuCard {
                        SectionTitle(text: "Your progress")
                        ProgressView(value: e.progress(in: program)).tint(Neu.accent)
                        Text("\(e.completedKeys.count) of \(program.sessionCount) sessions · started \(e.startDate.formatted(date: .abbreviated, time: .omitted))")
                            .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                        if let n = e.next(in: program), let plan = store.plan(id: n.planID) {
                            Button { startPlan(RunnablePlan(plan: plan, programID: program.id, programSessionKey: ProgramEnrollment.key(week: n.week, session: n.session))) } label: {
                                Label("Start week \(n.week + 1), session \(n.session + 1)", systemImage: "play.fill")
                                    .font(.rounded(16, .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                            }
                            .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                        } else {
                            Label("Program complete!", systemImage: "trophy.fill").font(.rounded(16, .bold)).foregroundStyle(.yellow)
                        }
                    }
                } else {
                    Button(action: enroll) {
                        Label("Start this program", systemImage: "flag.fill").font(.rounded(17, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }

                ForEach(Array(program.weeks.enumerated()), id: \.offset) { w, week in
                    NeuCard {
                        HStack {
                            Text(week.title).font(.rounded(17, .bold))
                            Spacer()
                            Text(week.focus).font(.rounded(12, .semibold)).foregroundStyle(Neu.accent)
                        }
                        ForEach(Array(week.sessions.enumerated()), id: \.offset) { s, pid in
                            if let plan = store.plan(id: pid) {
                                let key = ProgramEnrollment.key(week: w, session: s)
                                let done = enrollment?.completedKeys.contains(key) ?? false
                                NavigationLink { PlanDetailView(plan: plan, startPlan: { r in
                                    startPlan(RunnablePlan(plan: r.plan, programID: enrollment == nil ? nil : program.id,
                                                           programSessionKey: enrollment == nil ? nil : key))
                                }) } label: {
                                    HStack {
                                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(done ? Neu.positive : Neu.textSecondary)
                                        Text("Session \(s + 1): \(plan.name)").font(.rounded(14, .medium)).foregroundStyle(Neu.text)
                                        Spacer()
                                        Text("\(plan.minutes) min").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                    }
                                    .padding(10).neuInset(radius: 12)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if enrollment != nil {
                    Button("Leave program", role: .destructive) { confirmLeave = true }
                        .font(.rounded(14, .semibold)).frame(maxWidth: .infinity)
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Program")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Leave this program?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave program", role: .destructive) { enrollment?.active = false; try? ctx.save() }
        } message: { Text("Your progress is lost if you start it again later. Practice history stays.") }
    }

    private func enroll() {
        for e in enrollments where e.active { e.active = false }   // one program at a time
        ctx.insert(ProgramEnrollment(programID: program.id))
        try? ctx.save()
    }
}

// MARK: - Start practice sheet (centre tab button)

struct PracticeStartView: View {
    var onStart: (RunnablePlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(DrillStore.self) private var store
    @Query(sort: \CustomPlan.createdAt, order: .reverse) private var custom: [CustomPlan]
    @Query private var enrollments: [ProgramEnrollment]
    @State private var quickBlocks: [PlanBlock] = []
    @State private var picking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let e = enrollments.first(where: { $0.active }), let p = store.program(id: e.programID),
                       let n = e.next(in: p), let plan = store.plan(id: n.planID) {
                        SectionTitle(text: "Up next in \(p.name)")
                        startButton(plan, subtitle: "Week \(n.week + 1) · session \(n.session + 1) · \(plan.minutes) min",
                                    run: RunnablePlan(plan: plan, programID: p.id, programSessionKey: ProgramEnrollment.key(week: n.week, session: n.session)),
                                    highlight: true)
                    }

                    SectionTitle(text: "Quick session")
                    NeuCard {
                        if quickBlocks.isEmpty {
                            NeuNote("Pick a few drills and go.")
                        }
                        ForEach(quickBlocks) { b in
                            HStack {
                                Text(store.drill(id: b.drill)?.name ?? b.drill).font(.rounded(14, .medium))
                                Spacer()
                                Text("\(b.minutes) min").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                Button { quickBlocks.removeAll { $0.id == b.id } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neu.textSecondary) }
                                    .accessibilityLabel("Remove")
                            }
                        }
                        HStack(spacing: 10) {
                            Button { picking = true } label: {
                                Label("Add drill", systemImage: "plus").font(.rounded(14, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                            }
                            .buttonStyle(NeuButtonStyle(radius: 12))
                            if !quickBlocks.isEmpty {
                                Button { go(RunnablePlan(plan: PracticePlan(id: "quick", name: "Quick session", summary: "", place: "Anywhere", blocks: quickBlocks))) } label: {
                                    Label("Go", systemImage: "play.fill").font(.rounded(14, .bold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                                }
                                .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.accent))
                            }
                        }
                    }

                    if !custom.isEmpty {
                        SectionTitle(text: "Your plans")
                        ForEach(custom) { c in startButton(c.asPlan, subtitle: "\(drillCount(c.asPlan.blocks.count)) · \(c.asPlan.minutes) min", run: RunnablePlan(plan: c.asPlan)) }
                    }

                    SectionTitle(text: "Ready-made")
                    ForEach(store.plans) { p in startButton(p, subtitle: "\(drillCount(p.blocks.count)) · \(p.minutes) min · \(p.place)", run: RunnablePlan(plan: p)) }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Start practice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $picking) { DrillPickerView { d in quickBlocks.append(PlanBlock(drill: d.id, minutes: d.minutes)) } }
        }
        .presentationBackground(Neu.base)
    }

    private func startButton(_ plan: PracticePlan, subtitle: String, run: RunnablePlan, highlight: Bool = false) -> some View {
        Button { go(run) } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(Neu.accent)
                    .frame(width: 40, height: 40).neuInset(radius: 12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.name).font(.rounded(15, .bold)).foregroundStyle(Neu.text)
                    Text(subtitle).font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                }
                Spacer()
            }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(highlight ? Neu.accent.opacity(0.6) : .clear, lineWidth: 1.5))
            .neuRaised(radius: 16, depth: 4)
        }
        .buttonStyle(.plain)
    }

    private func go(_ r: RunnablePlan) { dismiss(); onStart(r) }
}
