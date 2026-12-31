import SwiftUI

private enum SectionTab: Hashable {
    case discover, ranking, activity, bookmarks, search
}

struct RootView: View {
    @Environment(AuthSession.self) private var auth
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @State private var tab = SectionTab.discover
    @State private var showAccountSheet = false
    @State private var showSettingsSheet = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("发现", systemImage: "square.grid.2x2.fill", value: .discover) {
                ArtworkStack {
                    DiscoverView(
                        onOpenAccount: { showAccountSheet = true },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                }
            }
            Tab("排行", systemImage: "trophy.fill", value: .ranking) {
                ArtworkStack {
                    RankingView { showAccountSheet = true }
                }
            }
            Tab("动态", systemImage: "person.2.fill", value: .activity) {
                ArtworkStack {
                    CollectionView(isActivity: true) { tab = .discover }
                }
            }
            Tab("收藏", systemImage: "heart.fill", value: .bookmarks) {
                ArtworkStack {
                    CollectionView(isActivity: false) { tab = .discover }
                }
            }
            Tab(value: .search, role: .search) {
                ArtworkStack { SearchView() }
            }
        }
        .task {
            await auth.restore()
        }
        .sheet(isPresented: $showAccountSheet) {
            AccountSheet()
                .tint(settings.accentColor.color)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheet {
                showAccountSheet = true
            }
            .tint(settings.accentColor.color)
            .preferredColorScheme(settings.appearance.colorScheme)
        }
        .alert(
            "操作失败",
            isPresented: Binding(
                get: { library.actionError != nil },
                set: { if !$0 { library.actionError = nil } }
            )
        ) {
            Button("好", role: .cancel) { library.actionError = nil }
        } message: {
            Text(library.actionError ?? "")
        }
    }
}

private struct ArtworkStack<Root: View>: View {
    @ViewBuilder let root: () -> Root

    var body: some View {
        NavigationStack {
            root()
                .navigationDestination(for: Artwork.self) { ArtworkDetail(work: $0) }
                .navigationDestination(for: ArtistRoute.self) { ArtistProfileView(route: $0) }
                .navigationDestination(for: UserConnectionRoute.self) { UserConnectionsView(route: $0) }
                .navigationDestination(for: SpotlightArticle.self) { SpotlightArticleView(article: $0) }
                .navigationDestination(for: RecommendedArtistsRoute.self) { _ in RecommendedArtistsView() }
                .navigationDestination(for: MangaSeriesRoute.self) { MangaSeriesView(route: $0) }
                .navigationDestination(for: MangaWatchlistRoute.self) { _ in MangaWatchlistView() }
                .navigationDestination(for: NovelItem.self) { NovelReaderView(novel: $0) }
                .navigationDestination(for: String.self) { term in
                    ResultsView(term: term)
                }
        }
    }
}
