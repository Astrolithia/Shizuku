import SwiftUI

private enum SectionTab: Hashable {
    case discover, ranking, activity, bookmarks, search
}

private enum SidebarShortcut: Hashable {
    case spotlight, watchlist, novels, history, downloads
}

private enum RootSelection: Hashable {
    case main(SectionTab)
    case shortcut(SidebarShortcut)
    case bookmarkTag(String)

    var isShortcut: Bool {
        if case .shortcut = self { return true }
        return false
    }

    var isBookmarkTag: Bool {
        if case .bookmarkTag = self { return true }
        return false
    }
}

struct RootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AuthSession.self) private var auth
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(LocalRecordsStore.self) private var records
    @State private var selection: RootSelection = .main(.discover)
    @State private var discoverPath = NavigationPath()
    @State private var discoverTapTracker = DiscoverTabTapTracker()
    @State private var discoverScrollRefreshToken = 0
    @State private var showAccountSheet = false
    @State private var showSettingsSheet = false

    private var sidebarBookmarkTags: [BookmarkTagCount] {
        let tags = library.isLiveMode
            ? library.bookmarkTags
            : library.offlineBookmarkTags(visibility: .public)
        return Array(tags.prefix(12))
    }

    private var tabSelectionBinding: Binding<RootSelection> {
        Binding(
            get: { selection },
            set: { newValue in
                let previous = selection
                selection = newValue
                if newValue == .main(.discover) {
                    handleDiscoverTabTap()
                } else if previous != newValue {
                    discoverTapTracker.reset()
                }
            }
        )
    }

    private func handleDiscoverTabTap() {
        let now = ProcessInfo.processInfo.systemUptime
        if discoverTapTracker.recordDiscoverTap(at: now) {
            if !discoverPath.isEmpty {
                discoverPath = NavigationPath()
            }
            discoverScrollRefreshToken += 1
        }
    }

    var body: some View {
        TabView(selection: tabSelectionBinding) {
            Tab("发现", systemImage: "square.grid.2x2.fill", value: RootSelection.main(.discover)) {
                ArtworkStack(path: $discoverPath) {
                    DiscoverView(
                        scrollRefreshToken: discoverScrollRefreshToken,
                        onOpenAccount: { showAccountSheet = true },
                        onOpenSettings: { showSettingsSheet = true }
                    )
                    .background {
                        DiscoverTabBarTapObserver(
                            discoverTitle: "发现",
                            isDiscoverSelected: selection == .main(.discover),
                            onDiscoverTabTapped: handleDiscoverTabTap
                        )
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
            }

            Tab("排行", systemImage: "trophy.fill", value: RootSelection.main(.ranking)) {
                ArtworkStack {
                    RankingView { showAccountSheet = true }
                }
            }

            Tab("动态", systemImage: "person.2.fill", value: RootSelection.main(.activity)) {
                ArtworkStack {
                    CollectionView(isActivity: true) { selection = .main(.discover) }
                }
            }

            Tab("收藏", systemImage: "heart.fill", value: RootSelection.main(.bookmarks)) {
                ArtworkStack {
                    CollectionView(isActivity: false) { selection = .main(.discover) }
                }
            }

            TabSection("探索与资料") {
                Tab("Pixivision 特辑", systemImage: "newspaper", value: RootSelection.shortcut(.spotlight)) {
                    ArtworkStack {
                        DiscoverView(
                            initialFeed: .spotlight,
                            onOpenAccount: { showAccountSheet = true },
                            onOpenSettings: { showSettingsSheet = true }
                        )
                    }
                }

                Tab("漫画追更", systemImage: "books.vertical", value: RootSelection.shortcut(.watchlist)) {
                    ArtworkStack {
                        MangaWatchlistView()
                    }
                }

                Tab("小说", systemImage: "book.closed", value: RootSelection.shortcut(.novels)) {
                    ArtworkStack {
                        StandaloneNovelTabView()
                    }
                }

                Tab("浏览历史", systemImage: "clock.arrow.circlepath", value: RootSelection.shortcut(.history)) {
                    ArtworkStack {
                        BrowsingHistoryView()
                    }
                }

                Tab("下载中心", systemImage: "arrow.down.circle", value: RootSelection.shortcut(.downloads)) {
                    ArtworkStack {
                        DownloadCenterView()
                    }
                }
            }
            .defaultVisibility(.hidden, for: .tabBar)
            .hidden(horizontalSizeClass == .compact && !selection.isShortcut)

            if !sidebarBookmarkTags.isEmpty {
                TabSection("收藏标签") {
                    ForEach(sidebarBookmarkTags) { tag in
                        Tab("#\(tag.name)", systemImage: "tag", value: RootSelection.bookmarkTag(tag.name)) {
                            ArtworkStack {
                                CollectionView(
                                    isActivity: false,
                                    initialBookmarkTag: tag.name
                                ) {
                                    selection = .main(.discover)
                                }
                            }
                        }
                    }
                }
                .defaultVisibility(.hidden, for: .tabBar)
                .hidden(horizontalSizeClass == .compact && !selection.isBookmarkTag)
            }

            Tab(value: RootSelection.main(.search), role: .search) {
                ArtworkStack { SearchView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewSidebarHeader {
            HStack(spacing: 10) {
                Image(systemName: "drop.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(settings.accentColor.color)
                Text("Shizuku · 雫")
                    .font(.title3.bold())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .tabViewSidebarFooter {
            VStack(spacing: 8) {
                Divider()
                HStack(spacing: 10) {
                    Button {
                        showAccountSheet = true
                    } label: {
                        HStack(spacing: 9) {
                            if let account = auth.account, auth.isSignedIn {
                                Avatar(url: account.avatarURL, fallbackInitial: String(account.name.prefix(1)), size: 32)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(account.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Text("@\(account.account)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            } else {
                                Image(systemName: "person.crop.circle.badge.plus")
                                    .font(.title3)
                                    .foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("登录 Pixiv")
                                        .font(.subheadline.weight(.semibold))
                                    Text("离线示例模式")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    Button {
                        showSettingsSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .frame(width: 34, height: 34)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("设置")
                }
                .padding(.vertical, 4)
            }
        }
        .onChange(of: sidebarBookmarkTags.map(\.name)) { _, names in
            if case let .bookmarkTag(tag) = selection, !names.contains(tag) {
                selection = .main(.bookmarks)
            }
        }
        .task {
            await auth.restore()
        }
        .task(id: "\(auth.isSignedIn)-\(horizontalSizeClass == .regular)") {
            if auth.isSignedIn && horizontalSizeClass == .regular {
                await library.loadBookmarkTags(visibility: .public)
            }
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
        .overlay(alignment: .top) {
            if let toastMessage = records.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toastMessage)
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.black.opacity(0.82), in: .capsule)
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                .padding(.top, 10)
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: records.toastMessage)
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
        .alert(
            "保存失败",
            isPresented: Binding(
                get: { records.saveError != nil },
                set: { if !$0 { records.saveError = nil } }
            )
        ) {
            Button("好", role: .cancel) { records.saveError = nil }
        } message: {
            Text(records.saveError ?? "")
        }
    }
}

private struct StandaloneNovelTabView: View {
    var body: some View {
        ScrollView {
            NovelFeedView()
                .padding(.top, 8)
                .padding(.bottom, 24)
        }
        .background(.canvas)
        .navigationTitle("小说")
    }
}

private struct ArtworkStack<Root: View>: View {
    private let externalPath: Binding<NavigationPath>?
    @State private var internalPath = NavigationPath()
    @ViewBuilder let root: () -> Root

    init(
        path: Binding<NavigationPath>? = nil,
        @ViewBuilder root: @escaping () -> Root
    ) {
        self.externalPath = path
        self.root = root
    }

    private var activePath: Binding<NavigationPath> {
        externalPath ?? $internalPath
    }

    var body: some View {
        NavigationStack(path: activePath) {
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
