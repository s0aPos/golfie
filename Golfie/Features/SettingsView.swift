import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Club.sortOrder) private var clubs: [Club]
    @AppStorage(BaselineSettings.modeKey) private var mode = "tour"
    @AppStorage(BaselineSettings.handicapKey) private var handicap = 15.0
    @State private var newClub = ""
    @State private var confirmWipe = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    AccentPickerCard()

                    NeuCard {
                        SectionTitle(text: "Strokes gained baseline")
                        HStack(spacing: 10) {
                            NeuChip(title: "Tour / scratch", selected: mode == "tour") { mode = "tour" }
                            NeuChip(title: "Handicap", selected: mode == "handicap") { mode = "handicap" }
                        }
                        if mode == "handicap" {
                            HStack {
                                Text("Target handicap").font(.rounded(15, .medium))
                                Spacer()
                                Stepper("\(Int(handicap))", value: $handicap, in: 1...36, step: 1).fixedSize()
                            }
                        }
                        Text("Expected-strokes curves are approximations of published tour data. Handicap baselines scale them up so you're compared with a typical player of that level.")
                            .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                    }

                    NeuCard {
                        SectionTitle(text: "My bag")
                        ForEach(clubs) { c in
                            HStack {
                                Text(c.name).font(.rounded(15, .semibold))
                                Spacer()
                                Toggle("", isOn: Binding(get: { c.enabled }, set: { c.enabled = $0; try? ctx.save() }))
                                    .labelsHidden()
                            }
                        }
                        HStack(spacing: 10) {
                            TextField("Add club (e.g. 2 Iron)", text: $newClub)
                                .font(.rounded(15)).padding(12).neuInset(radius: 12)
                            Button {
                                let name = newClub.trimmingCharacters(in: .whitespaces)
                                guard !name.isEmpty else { return }
                                ctx.insert(Club(name: name, sortOrder: (clubs.map(\.sortOrder).max() ?? 0) + 1))
                                try? ctx.save()
                                newClub = ""
                            } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                                .buttonStyle(NeuButtonStyle(tint: Neu.accent))
                        }
                        Text("\(clubs.filter(\.enabled).count) clubs active · distances in yards, putts in feet")
                            .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                    }

                    BackupCard()

                    NeuCard {
                        SectionTitle(text: "Data")
                        NavigationLink { CoursesView() } label: {
                            Label("Manage courses", systemImage: "map.fill").frame(maxWidth: .infinity, alignment: .leading)
                                .font(.rounded(15, .semibold)).padding(14)
                        }
                        .buttonStyle(NeuButtonStyle())
                        Button { DemoData.load(into: ctx) } label: {
                            Label("Load demo rounds", systemImage: "wand.and.stars").frame(maxWidth: .infinity, alignment: .leading)
                                .font(.rounded(15, .semibold)).padding(14)
                        }
                        .buttonStyle(NeuButtonStyle())
                        Button { confirmWipe = true } label: {
                            Label("Delete all rounds", systemImage: "trash").frame(maxWidth: .infinity, alignment: .leading)
                                .font(.rounded(15, .semibold)).padding(14)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.negative))
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.bold) } }
            .confirmationDialog("Delete every round?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete all rounds", role: .destructive) {
                    try? BackupService.deleteAll(Round.self, in: ctx)
                    try? ctx.save()
                }
            } message: { Text("Courses and your bag are kept. This can't be undone.") }
        }
        .presentationBackground(Neu.base)
    }
}
