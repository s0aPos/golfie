import SwiftUI
import SwiftData

struct CourseSearchView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [APICourse] = []
    @State private var loading = false
    @State private var error: String?
    @State private var selected: PendingImport?
    @Query private var savedCourses: [Course]
    @State private var searched = false
    private let client = GolfCourseAPIClient()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !GolfCourseAPIClient.isConfigured {
                    NeuCard {
                        Label("API key needed", systemImage: "key.fill").font(.rounded(16, .bold)).foregroundStyle(Neu.accent)
                        Text("1. Sign up free at golfcourseapi.com and copy your API key.\n2. Paste it into Config/Secrets.xcconfig after GOLF_COURSE_API_KEY =\n3. Rebuild the app.\nYou can still add courses by hand without a key.")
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
                if GolfCourseAPIClient.isConfigured {
                    NeuNote("Free plan: 35 requests a day. A search uses 1; opening a course's tees uses 1 more.")
                }
                if loading { ProgressView().padding() }
                if searched, !loading, error == nil, results.isEmpty {
                    NeuNote("No courses matched. Try the club's name without \"Golf Club\" or \"Country Club\", or a shorter word.")
                }
                if let error {
                    Text(error).font(.rounded(13)).foregroundStyle(Neu.negative)
                }
                ForEach(results) { c in
                    Button { Task { await open(c) } } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.displayName).font(.rounded(15, .bold)).multilineTextAlignment(.leading)
                                Text([c.location?.summary, c.teeCount > 0 ? "\(c.teeCount) tees" : nil]
                                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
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
        .sheet(item: $selected) { p in
            TeePicker(course: p.course) { tee in importCourse(p, tee: tee) }
                .presentationDetents([.medium, .large])
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        loading = true; error = nil; results = []
        Task {
            defer { loading = false; searched = true }
            do { results = try await client.search(q) }
            catch { self.error = error.localizedDescription }
        }
    }

    private func open(_ c: APICourse) async {
        loading = true; error = nil
        defer { loading = false }
        do {
            var (full, raw) = try await client.courseWithRaw(id: c.id)
            if full.location == nil { full.location = c.location }
            guard !CourseImporter.savedTees(full).isEmpty else {
                error = "GolfCourseAPI has no hole-by-hole data for \(full.displayName). Add it by hand with Add course."
                return
            }
            selected = PendingImport(course: full, raw: raw)
        }
        catch { self.error = error.localizedDescription }
    }

    /// Saves every tee and field. Re-importing a course you already have refreshes it instead of duplicating.
    private func importCourse(_ p: PendingImport, tee: SavedTee) {
        guard let fresh = CourseImporter.makeCourse(from: p.course, chosen: tee, raw: p.raw) else { return }
        if let existing = savedCourses.first(where: { $0.apiCourseID == p.course.id }) {
            existing.name = fresh.name
            existing.clubName = fresh.clubName; existing.courseName = fresh.courseName
            existing.address = fresh.address; existing.city = fresh.city
            existing.state = fresh.state; existing.country = fresh.country
            existing.latitude = fresh.latitude; existing.longitude = fresh.longitude
            existing.apiRawJSON = fresh.apiRawJSON
            existing.tees = fresh.tees
            existing.useTee(tee)
        } else {
            ctx.insert(fresh)
        }
        try? ctx.save()
        selected = nil
        dismiss()
    }
}

struct PendingImport: Identifiable {
    var course: APICourse
    var raw: Data?
    var id: String { course.id }
}

private struct TeePicker: View {
    var course: APICourse
    var onPick: (SavedTee) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(course.displayName).font(.rounded(20, .heavy))
                if let loc = course.location?.summary, !loc.isEmpty {
                    Text(loc).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                }
                SectionTitle(text: "Choose your usual tees")
                NeuNote("All tees are saved on your phone, so you can switch later without using a request.")
                TeeOptionList(tees: CourseImporter.savedTees(course), selected: nil, onPick: onPick)
            }
            .padding(20)
        }
        .neuScreen()
    }
}

/// Tee boxes grouped into men's and women's, each showing par, yardage and rating / slope.
struct TeeOptionList: View {
    var tees: [SavedTee]
    var selected: SavedTee?
    var onPick: (SavedTee) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(["male", "female"], id: \.self) { g in
                let group = tees.filter { $0.gender == g }
                if !group.isEmpty {
                    Text(g == "male" ? "Men's tees" : "Women's tees").font(.rounded(13, .semibold)).foregroundStyle(Neu.textSecondary)
                    ForEach(group) { t in
                        Button { onPick(t) } label: {
                            HStack {
                                if selected == t {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Neu.accent)
                                }
                                Text(t.name).font(.rounded(16, .bold))
                                Spacer()
                                Text(t.summary).font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                            }
                            .padding(14).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(NeuButtonStyle(tint: selected == t ? Neu.accent : Neu.text))
                        .accessibilityAddTraits(selected == t ? .isSelected : [])
                    }
                }
            }
        }
    }
}
