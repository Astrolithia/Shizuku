import SwiftUI

@main
struct ShizukuApp: App {
    @State private var library: Library

    init() {
        var defaults = UserDefaults.standard
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITesting"),
           let suite = UserDefaults(suiteName: "Shizuku.UITests") {
            defaults = suite
            if ProcessInfo.processInfo.arguments.contains("-ResetFixtures") {
                defaults.removePersistentDomain(forName: "Shizuku.UITests")
            }
        }
        #endif
        library = Library(catalog: SampleCatalog(), defaults: defaults)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(library)
                .tint(.pink)
        }
    }
}
