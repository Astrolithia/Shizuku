import SwiftUI

@main
struct ShizukuApp: App {
    @State private var auth: AuthSession
    @State private var library: Library
    @State private var settings: AppSettings
    @State private var records: LocalRecordsStore
    private let imageLoader = PixivImageLoader()

    init() {
        var defaults = UserDefaults.standard
        var credentialStore: any CredentialStoring = KeychainCredentialStore()
        var feedCache: any FeedSnapshotCaching = DiskFeedSnapshotCache()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITesting") {
            credentialStore = InMemoryCredentialStore()
            feedCache = InMemoryFeedSnapshotCache()
            if let suite = UserDefaults(suiteName: "Shizuku.UITests") {
                defaults = suite
                if ProcessInfo.processInfo.arguments.contains("-ResetFixtures") {
                    defaults.removePersistentDomain(forName: "Shizuku.UITests")
                }
            }
        }
        #endif

        let authSession = AuthSession(credentialStore: credentialStore)
        let apiClient = PixivAPIClient(
            tokenProvider: { try await authSession.validAccessToken() },
            tokenRefresher: { try await authSession.forceRefreshAccessToken() }
        )

        _auth = State(initialValue: authSession)
        _library = State(
            initialValue: Library(
                catalog: SampleCatalog(),
                auth: authSession,
                api: apiClient,
                defaults: defaults,
                feedCache: feedCache
            )
        )
        _settings = State(initialValue: AppSettings(defaults: defaults))
        _records = State(initialValue: LocalRecordsStore(defaults: defaults))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth)
                .environment(library)
                .environment(settings)
                .environment(records)
                .environment(\.pixivImageLoader, imageLoader)
                .preferredColorScheme(settings.appearance.colorScheme)
                .tint(settings.accentColor.color)
        }
    }
}
