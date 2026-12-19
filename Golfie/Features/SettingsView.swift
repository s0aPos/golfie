import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var confirmWipe = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    AccentPickerCard()

                    BackupCard()

                    NeuCard {
                        SectionTitle(text: "Data")
                        Button { PracticeDemo.load(into: ctx) } label: {
                            Label("Load demo practice history", systemImage: "wand.and.stars").frame(maxWidth: .infinity, alignment: .leading)
                                .font(.rounded(15, .semibold)).padding(14)
                        }
                        .buttonStyle(NeuButtonStyle())
                        Button { confirmWipe = true } label: {
                            Label("Delete practice history", systemImage: "trash").frame(maxWidth: .infinity, alignment: .leading)
                                .font(.rounded(15, .semibold)).padding(14)
                        }
                        .buttonStyle(NeuButtonStyle(tint: Neu.negative))
                        NeuNote("Deletes drill sessions and practice sessions. Plans, programs, swing clips and sim data are kept.")
                    }

                    NeuCard {
                        SectionTitle(text: "About")
                        NeuNote("Golfie is a drill-focused practice app: 40 drills with progressions, a fault finder, practice plans and programs, and camera checks. All data stays on this phone.")
                    }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.bold) } }
            .confirmationDialog("Delete your practice history?", isPresented: $confirmWipe, titleVisibility: .visible) {
                Button("Delete practice history", role: .destructive) {
                    try? BackupService.deleteAll(DrillLog.self, in: ctx)
                    try? BackupService.deleteAll(PracticeSession.self, in: ctx)
                    try? ctx.save()
                }
            } message: { Text("This can't be undone. Back up first if you might want it.") }
        }
        .presentationBackground(Neu.base)
    }
}
