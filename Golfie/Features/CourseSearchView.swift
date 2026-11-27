import SwiftUI
import SwiftData

struct CourseSearchView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [APICourse] = []
    @State private var loading = false
    @State private var error: String?
    @State private var selected: APICourse?
    private let client = GolfCourseAPIClient()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !GolfCourseAPIClient.isConfigured {
                    NeuCard {
                        Label("API key needed", systemImage: "key.fill").font(.rounded(16, .bold)).foregroundStyle(Neu.accent)
                        Text("Create a free key at golfcourseapi.com, put it in Config/Secrets.xcconfig as GOLF_COURSE_API_KEY, then rebuild. Manual course entry works without it.")
                            .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                    }
                }
                HStack(spacing: 10) {
                    TextField("Search course or club", text: $query)
                        .font(.rounded(16, .semibold)).submitLabel(.search)
                        .onSubmit(search)
                        .padding(14).neuInset(radius: 14)
                    Button(action: search) {
                        Image(systemName: "magnifyingglass").frame(width: 48, height: 48)
                    }
                    .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                }
                if loading { ProgressView().padding() }
                if let error {
                    Text(error).font(.rounded(13)).foregroundStyle(Neu.negative)
                }
                ForEach(results) { c in
                    Button { Task { await open(c) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.displayName).font(.rounded(15, .bold)).multilineTextAlignment(.leading)
                                Text(c.location?.summary ?? "").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
                        }
                        .padding(14).neuRaised(radius: 16, depth: 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Import course")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { c in
            TeePicker(course: c) { tee in importCourse(c, tee: tee) }
                .presentationDetents([.medium, .large])
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        loading = true; error = nil
        Task {
            defer { loading = false }
            do { results = try await client.search(q) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func open(_ c: APICourse) async {
        if !c.allTees.isEmpty { selected = c; return }
        loading = true
        defer { loading = false }
        do { selected = try await client.course(id: c.id) }
        catch { self.error = error.localizedDescription }
    }

    private func importCourse(_ c: APICourse, tee: APITee) {
        let holes = tee.holes ?? []
        guard !holes.isEmpty else { error = "That tee has no hole data. Add the course manually."; return }
        let course = Course(name: c.displayName,
                            pars: holes.map { $0.par ?? 4 },
                            yards: holes.map { $0.yardage ?? 0 },
                            strokeIndexes: holes.map { $0.handicap ?? 0 },
                            teeName: tee.tee_name, apiID: c.id)
        course.latitude = c.location?.latitude
        course.longitude = c.location?.longitude
        ctx.insert(course)
        try? ctx.save()
        selected = nil
        dismiss()
    }
}

private struct TeePicker: View {
    var course: APICourse
    var onPick: (APITee) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(course.displayName).font(.rounded(20, .heavy))
                SectionTitle(text: "Choose your tees")
                if course.allTees.isEmpty {
                    Text("No tee data available for this course.").foregroundStyle(Neu.textSecondary)
                }
                ForEach(course.allTees, id: \.self) { t in
                    Button { onPick(t) } label: {
                        HStack {
                            Text(t.tee_name ?? "Tee").font(.rounded(16, .bold))
                            Spacer()
                            Text([t.par_total.map { "Par \($0)" }, t.total_yards.map { "\($0) yd" },
                                  t.course_rating.map { String(format: "%.1f", $0) }, t.slope_rating.map { "/\($0)" }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                        }
                        .padding(14).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(NeuButtonStyle())
                }
            }
            .padding(20)
        }
        .neuScreen()
    }
}
