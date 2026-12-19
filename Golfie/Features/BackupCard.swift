import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Settings card: export everything to a JSON file in Files, or restore from one.
struct BackupCard: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage(BackupService.lastBackupKey) private var lastBackup: Double = 0

    @State private var exportDoc: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pending: GolfieBackup?
    @State private var message: String?
    @State private var error: String?

    private var lastText: String {
        guard lastBackup > 0 else { return "Never backed up" }
        let d = Date(timeIntervalSince1970: lastBackup)
        return "Last backup \(d.formatted(.relative(presentation: .named)))"
    }
    private var overdue: Bool { lastBackup == 0 || Date.now.timeIntervalSince1970 - lastBackup > 14 * 86_400 }

    var body: some View {
        NeuCard {
            HStack {
                SectionTitle(text: "Backup")
                Spacer()
                Label(lastText, systemImage: overdue ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.rounded(11, .semibold))
                    .foregroundStyle(overdue ? .orange : Neu.positive)
            }
            NeuNote("Saves your drill practice, sessions, plans, programs, clip notes and drawings, sim sessions, putting history and settings to one file. Keep it in iCloud Drive so it survives a lost phone or reinstall. Videos aren’t included.")

            Button(action: export) {
                Label("Back up to Files", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, alignment: .leading)
                    .font(.rounded(15, .semibold)).padding(14)
            }
            .buttonStyle(NeuButtonStyle(tint: Neu.accent))

            Button { showImporter = true } label: {
                Label("Restore from backup", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, alignment: .leading)
                    .font(.rounded(15, .semibold)).padding(14)
            }
            .buttonStyle(NeuButtonStyle())

            if let message {
                Label(message, systemImage: "checkmark.circle.fill").font(.rounded(12, .semibold)).foregroundStyle(Neu.positive)
            }
        }
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json,
                      defaultFilename: BackupService.fileName()) { result in
            switch result {
            case .success:
                lastBackup = Date.now.timeIntervalSince1970
                message = "Backup saved"
            case .failure(let e):
                error = e.localizedDescription
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .failure(let e): error = e.localizedDescription
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { pending = try BackupService.decode(Data(contentsOf: url)) }
                catch { self.error = error.localizedDescription }
            }
        }
        .confirmationDialog("Replace all data with this backup?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("Replace everything", role: .destructive) { restore() }
        } message: {
            if let p = pending {
                Text("Backup from \(p.exportedAt.formatted(date: .abbreviated, time: .shortened)): \(p.summary). Everything currently in Golfie will be replaced. Back up first if you might need it.")
            }
        }
        .alert("Backup problem", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }

    private func export() {
        do {
            exportDoc = BackupDocument(data: try BackupService.encode(BackupService.make(ctx)))
            showExporter = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func restore() {
        guard let b = pending else { return }
        do {
            try BackupService.restore(b, into: ctx)
            message = "Restored \(b.summary)"
        } catch {
            self.error = error.localizedDescription
        }
        pending = nil
    }
}
