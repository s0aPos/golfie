import SwiftUI
import SwiftData

struct StartRoundView: View {
    var onStart: (Round) -> Void
    @Query(sort: \Course.name) private var courses: [Course]
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if courses.isEmpty {
                        NeuCard {
                            Text("No courses yet").font(.rounded(18, .bold))
                            Text("Add a course manually or import one from search.")
                                .font(.rounded(14)).foregroundStyle(Neu.textSecondary)
                        }
                    }
                    ForEach(courses) { c in
                        Button {
                            let r = Round(courseName: c.name, pars: c.pars, yards: c.yards)
                            ctx.insert(r)
                            try? ctx.save()
                            onStart(r)
                        } label: { CourseRow(course: c, trailing: "flag.fill") }
                            .buttonStyle(.plain)
                    }
                    NavigationLink { CourseFormView(course: nil) } label: {
                        Label("Add course", systemImage: "plus").font(.rounded(16, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                    NavigationLink { CourseSearchView() } label: {
                        Label("Import from search", systemImage: "magnifyingglass").font(.rounded(16, .bold))
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(NeuButtonStyle())
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Start Round")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
        }
        .presentationBackground(Neu.base)
    }
}

struct CourseRow: View {
    var course: Course
    var trailing: String = "chevron.right"
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "map.fill").foregroundStyle(Neu.accent).frame(width: 44, height: 44).neuInset(radius: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(course.name).font(.rounded(16, .bold)).lineLimit(1)
                Text("\(course.holeCount) holes · Par \(course.totalPar) · \(course.totalYards) yd\(course.teeName.map { " · \($0)" } ?? "")")
                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            Image(systemName: trailing).foregroundStyle(Neu.textSecondary)
        }
        .padding(14)
        .neuRaised(radius: 18, depth: 4)
    }
}

struct CoursesView: View {
    @Query(sort: \Course.name) private var courses: [Course]
    @Environment(\.modelContext) private var ctx

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(courses) { c in
                    NavigationLink { CourseFormView(course: c) } label: { CourseRow(course: c) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete course", role: .destructive) { ctx.delete(c); try? ctx.save() }
                        }
                }
                NavigationLink { CourseFormView(course: nil) } label: {
                    Label("Add course", systemImage: "plus").font(.rounded(16, .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                NavigationLink { CourseSearchView() } label: {
                    Label("Import from search", systemImage: "magnifyingglass").font(.rounded(16, .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                }
                .buttonStyle(NeuButtonStyle())
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Courses")
    }
}

/// Manual course setup with quick templates. Pass nil to create.
struct CourseFormView: View {
    var course: Course?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pars: [Int] = CourseTemplates.par72
    @State private var yards: [Int] = CourseTemplates.yards(for: CourseTemplates.par72)

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                TextField("Course name", text: $name)
                    .font(.rounded(17, .semibold))
                    .padding(14).neuInset(radius: 14)

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Quick templates")
                    HStack(spacing: 10) {
                        NeuChip(title: "Par 72", selected: pars == CourseTemplates.par72) { apply(CourseTemplates.par72) }
                        NeuChip(title: "Par 70", selected: pars == CourseTemplates.par70) { apply(CourseTemplates.par70) }
                        NeuChip(title: "9 holes", selected: pars.count == 9) { apply(Array(CourseTemplates.par72.prefix(9))) }
                    }
                }

                VStack(spacing: 10) {
                    HStack {
                        SectionTitle(text: "Holes")
                        Spacer()
                        Text("Par \(pars.reduce(0, +)) · \(yards.reduce(0, +)) yd")
                            .font(.rounded(13, .semibold)).foregroundStyle(Neu.textSecondary)
                    }
                    ForEach(pars.indices, id: \.self) { i in
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.rounded(15, .heavy)).frame(width: 32, height: 32).neuInset(radius: 10)
                            Picker("Par", selection: $pars[i]) {
                                ForEach(3...5, id: \.self) { Text("Par \($0)").tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 160)
                            Spacer()
                            TextField("yd", value: $yards[i], format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .font(.rounded(15, .semibold))
                                .frame(width: 64)
                                .padding(8).neuInset(radius: 10)
                        }
                        .padding(10).neuRaised(radius: 14, depth: 3)
                    }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .neuScreen()
        .navigationTitle(course == nil ? "New course" : "Edit course")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save", action: save).fontWeight(.bold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if let course {
                name = course.name; pars = course.pars; yards = course.yards
            }
        }
    }

    private func apply(_ p: [Int]) {
        pars = p
        yards = CourseTemplates.yards(for: p)
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let course {
            course.name = trimmed; course.pars = pars; course.yards = yards
        } else {
            ctx.insert(Course(name: trimmed, pars: pars, yards: yards))
        }
        try? ctx.save()
        dismiss()
    }
}

enum CourseTemplates {
    static let par72 = [4, 4, 3, 5, 4, 4, 3, 4, 5, 4, 4, 3, 5, 4, 4, 3, 4, 5]
    static let par70 = [4, 4, 3, 4, 4, 4, 3, 4, 5, 4, 4, 3, 4, 4, 4, 3, 4, 5]
    static func yards(for pars: [Int]) -> [Int] {
        pars.map { $0 == 3 ? 165 : ($0 == 4 ? 385 : 520) }
    }
}
