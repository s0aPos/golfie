import SwiftUI
import SwiftData

/// A CSV that has been read but not saved yet. The user can fix the column mapping before saving.
struct SimImportDraft: Identifiable {
    let id = UUID()
    var fileName: String
    var table: SimTable
    var mapping: [SimField: Int]
    var meters: Bool
    var flipLR = false
    var date = Date.now

    init(fileName: String, table: SimTable) {
        self.fileName = fileName
        self.table = table
        mapping = SimCSV.detectMapping(headers: table.headers)
        meters = SimCSV.detectMeters(table, mapping)
    }

    var result: (shots: [ParsedShot], skipped: Int) {
        SimCSV.extract(table, mapping: mapping, meters: meters, flipLR: flipLR)
    }
    var missing: [SimField] { SimField.allCases.filter { $0.required && mapping[$0] == nil } }
}

struct SimImportView: View {
    @State var draft: SimImportDraft
    var onSaved: () -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let result = draft.result
        let byClub = Dictionary(grouping: result.shots, by: \.club)
        let clubs = byClub.keys.sorted { SimCSV.sortKey($0) < SimCSV.sortKey($1) }

        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    NeuCard {
                        HStack(spacing: 14) {
                            Image(systemName: "doc.text.fill").font(.title2).foregroundStyle(Neu.accent)
                                .frame(width: 48, height: 48).neuInset(radius: 14)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(draft.fileName).font(.rounded(15, .bold)).lineLimit(1)
                                Text("\(draft.table.source) · \(result.shots.count) shots · \(clubs.count) clubs\(result.skipped > 0 ? " · \(result.skipped) row\(result.skipped == 1 ? "" : "s") skipped" : "")")
                                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                            }
                        }
                        DatePicker("Session date", selection: $draft.date, displayedComponents: [.date, .hourAndMinute])
                            .font(.rounded(15, .medium))
                    }

                    if !draft.missing.isEmpty {
                        NeuCard {
                            Label("Pick the \(draft.missing.map(\.label).joined(separator: ", ")) column below", systemImage: "exclamationmark.triangle.fill")
                                .font(.rounded(14, .semibold)).foregroundStyle(.orange)
                            NeuNote("Golfie couldn't find it by name. Choose which column in your file holds it.")
                        }
                    }

                    NeuCard {
                        SectionTitle(text: "Columns")
                        ForEach(SimField.allCases) { f in
                            HStack {
                                Text(f.label + (f.required ? " *" : "")).font(.rounded(14, .medium))
                                Spacer()
                                Picker(f.label, selection: binding(f)) {
                                    Text("None").tag(-1)
                                    ForEach(draft.table.headers.indices, id: \.self) { i in
                                        Text(draft.table.headers[i].isEmpty ? "Column \(i + 1)" : draft.table.headers[i]).tag(i)
                                    }
                                }
                                .labelsHidden()
                                .tint(draft.mapping[f] == nil ? Neu.textSecondary : Neu.accent)
                            }
                        }
                        NeuRow(title: "Distances are in metres") { Toggle("", isOn: $draft.meters).labelsHidden() }
                        NeuRow(title: "Swap left / right") { Toggle("", isOn: $draft.flipLR).labelsHidden() }
                        NeuNote("Golfie treats negative or \"L\" offline values as left. If your shots show up mirrored, turn on Swap left / right.")
                    }

                    if !clubs.isEmpty {
                        NeuCard {
                            SectionTitle(text: "Preview")
                            ForEach(clubs, id: \.self) { c in
                                let shots = byClub[c] ?? []
                                let st = Dispersion.stats(shots.map { DispersionPoint(offline: $0.offline, carry: $0.carry) })
                                HStack {
                                    Text(c).font(.rounded(14, .bold)).frame(width: 90, alignment: .leading)
                                    Text("\(shots.count) shots").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                                    Spacer()
                                    Text(st.map { String(format: "%.0f yd · %@", $0.meanCarry, $0.biasText) } ?? "—")
                                        .font(.rounded(12, .semibold).monospacedDigit())
                                }
                                .padding(10).neuInset(radius: 12)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Import session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { save(result.shots) }.fontWeight(.bold)
                        .disabled(!draft.missing.isEmpty || result.shots.isEmpty)
                }
            }
        }
        .presentationBackground(Neu.base)
    }

    private func binding(_ f: SimField) -> Binding<Int> {
        Binding(get: { draft.mapping[f] ?? -1 },
                set: { draft.mapping[f] = $0 < 0 ? nil : $0 })
    }

    private func save(_ shots: [ParsedShot]) {
        let session = SimSession(date: draft.date, source: draft.table.source, fileName: draft.fileName)
        ctx.insert(session)
        for p in shots {
            let s = SimShot(p)
            ctx.insert(s)
            s.session = session
        }
        try? ctx.save()
        onSaved()
        dismiss()
    }
}
