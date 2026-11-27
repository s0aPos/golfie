import SwiftUI
import SwiftData

/// Every SwiftData model in the app. Add new models here (the app and tests both use this list).
enum GolfieSchema {
    static let models: [any PersistentModel.Type] = [Course.self, Round.self, Shot.self, Club.self,
                                                     SimSession.self, SimShot.self, DrillLog.self]
}

@main
struct GolfieApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    let container: ModelContainer = {
        let schema = Schema(GolfieSchema.models)
        let inMemory = ProcessInfo.processInfo.arguments.contains("-uiTestInMemory")
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do { return try ModelContainer(for: schema, configurations: [config]) }
        catch { fatalError("Could not create ModelContainer: \(error)") }
    }()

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
                .onAppear { Seed.ensureBag(container.mainContext) }
        }
        .modelContainer(container)
    }
}

enum Seed {
    @MainActor static func ensureBag(_ ctx: ModelContext) {
        let count = (try? ctx.fetchCount(FetchDescriptor<Club>())) ?? 0
        guard count == 0 else { return }
        for (i, name) in Club.defaultBag.enumerated() {
            ctx.insert(Club(name: name, sortOrder: i))
        }
        try? ctx.save()
    }
}
