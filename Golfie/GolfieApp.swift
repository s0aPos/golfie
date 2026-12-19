import SwiftUI
import SwiftData

/// Every SwiftData model in the app. Add new models here (the app and tests both use this list).
enum GolfieSchema {
    static let models: [any PersistentModel.Type] = [
        DrillLog.self, PracticeSession.self, CustomPlan.self, ProgramEnrollment.self, SwingClip.self,
        SimSession.self, SimShot.self,
    ]

    /// Opens the on-disk store. Older versions of Golfie stored rounds and courses; SwiftData drops those
    /// tables automatically. If the store still can't be opened, it is moved aside (never deleted) and a
    /// fresh one is created, so the app always launches.
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        if let c = try? ModelContainer(for: schema, configurations: [config]) { return c }
        if !inMemory { moveStoreAside(config.url) }
        do { return try ModelContainer(for: schema, configurations: [config]) }
        catch { fatalError("Could not create ModelContainer: \(error)") }
    }

    private static func moveStoreAside(_ url: URL) {
        let fm = FileManager.default
        let stamp = Int(Date().timeIntervalSince1970)
        for suffix in ["", "-shm", "-wal"] {
            let src = URL(fileURLWithPath: url.path + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            try? fm.moveItem(at: src, to: URL(fileURLWithPath: url.path + ".old-\(stamp)" + suffix))
        }
    }
}

@main
struct GolfieApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    let container = GolfieSchema.makeContainer(inMemory: ProcessInfo.processInfo.arguments.contains("-uiTestInMemory"))

    init() {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        let white = UIColor.white.withAlphaComponent(0.92)
        appearance.titleTextAttributes = [.foregroundColor: white]
        appearance.largeTitleTextAttributes = [.foregroundColor: white]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .environment(DrillStore.shared)
        }
        .modelContainer(container)
    }
}
