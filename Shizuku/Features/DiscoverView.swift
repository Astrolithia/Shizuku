import SwiftUI

struct DiscoverView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Library.self) private var library
    @State private var selected: DiscoverFeedKind
    @State private var selectedTag: String?
    @State private var tagWorks: [Artwork] = []
    @State private var tagLoading = false
    @State private var tagError: String?
    @State private var index = 0
    @State private var paneWidth: CGFloat = 0
    @State private var isDoubleTapRefreshing = false
    @State private var doubleTapHapticTick = 0
    @AppStorage("grid.columns") private var columns = ArtworkGrid.defaultColumns
    @AppStorage("grid.regular.columns") private var regularColumnsOverride = 0

    let scrollRefreshToken: Int
    let onOpenAccount: () -> Void
    let onOpenSettings: () -> Void

    private static let topAnchorID = "discoverHeroTop"

    init(
        initialFeed: DiscoverFeedKind = .recommended,
        scrollRefreshToken: Int = 0,
        onOpenAccount: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        _selected = State(initialValue: initialFeed)
        self.scrollRefreshToken = scrollRefreshToken
        self.onOpenAccount = onOpenAccount
        self.onOpenSettings = onOpenSettings
    }

    private var horizontalInset: CGFloat {
        horizontalSizeClass == .regular ? 24 : 18
    }

    private let categories: [DiscoverFeedKind] = [
        .recommended, .illustration, .manga, .novel, .spotlight, .latest
    ]

    private var heroSourceKind: DiscoverFeedKind {
        switch selected {
        case .spotlight, .novel: .recommended
        default: selected
        }
    }

    private var activeWorks: [Artwork] {
        if library.isLiveMode {
            return library.discoverWorks[heroSourceKind] ?? []
        }
        return library.catalog.works
    }

    private var featuredIndex: Int {
        guard !activeWorks.isEmpty else { return 0 }
        return min(index, activeWorks.count - 1)
    }

    private var gridEntries: [Artwork] {
        if library.isLiveMode {
            guard !activeWorks.isEmpty else { return [] }
            let heroID = activeWorks[featuredIndex].id
            return activeWorks.filter { $0.id != heroID }
        }
        let works = library.catalog.works
        switch selected {
        case .recommended:
            return works.filter { $0.id != works[featuredIndex].id }
        case .manga, .novel, .spotlight:
            return []
        case .illustration:
            return works.sorted { $0.artist < $1.artist }
        case .latest:
            return works
        }
    }

    private var isLoading: Bool {
        library.isLiveMode && library.discoverLoading.contains(selected)
    }

    private var currentError: String? {
        library.isLiveMode ? library.discoverError[selected] : nil
    }

    private var showsTagStrip: Bool {
        selected == .recommended || selected == .illustration
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(spacing: 0) {
                    Group {
                        if !activeWorks.isEmpty {
                            FeaturedArtwork(
                                works: activeWorks,
                                index: Binding(
                                    get: { featuredIndex },
                                    set: { index = $0 }
                                ),
                                isLiveMode: library.isLiveMode,
                                isWideHero: ShizukuGridLayout.usesWideHero(
                                    paneWidth: paneWidth,
                                    isRegularWidth: horizontalSizeClass == .regular
                                ),
                                onRefresh: {
                                    Task { await refreshActiveSection() }
                                },
                                onOpenAccount: onOpenAccount,
                                onOpenSettings: onOpenSettings
                            )
                        } else {
                            topBarFallback
                        }
                    }
                    .id(Self.topAnchorID)

                    Chips(labels: categories.map(\.rawValue), selected: selected.rawValue) { raw in
                        if let next = DiscoverFeedKind(rawValue: raw) {
                            selected = next
                            selectedTag = nil
                            index = 0
                        }
                    }
                    .padding(.vertical, 12)

                    if showsTagStrip && !library.discoverTagTopics.isEmpty {
                        discoverTagStrip
                            .padding(.bottom, 12)
                    }

                    bodyContent

                    footerView
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                    let quantized = floor(newWidth)
                    if quantized > 1, abs(quantized - paneWidth) >= 1 {
                        paneWidth = quantized
                    }
                }
            }
            .refreshable {
                await refreshActiveSection()
            }
            .onChange(of: scrollRefreshToken) { _, _ in
                doubleTapHapticTick += 1
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
                    scrollProxy.scrollTo(Self.topAnchorID, anchor: .top)
                }
                Task {
                    await performDoubleTapRefresh()
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: doubleTapHapticTick)
        .onChange(of: library.isLiveMode) { _, _ in
            index = 0
        }
        .task(id: "\(library.isLiveMode)-\(selected.rawValue)") {
            guard library.isLiveMode else { return }
            switch selected {
            case .spotlight:
                async let spotlightTask: Void = library.loadSpotlightArticles()
                async let heroTask: Void = library.loadDiscover(.recommended)
                _ = await (spotlightTask, heroTask)
            case .novel:
                async let heroTask: Void = library.loadDiscover(.recommended)
                async let novelTask: Void = library.loadNovels(feed: .recommended)
                _ = await (heroTask, novelTask)
            case .recommended:
                async let feedTask: Void = library.loadDiscover(.recommended)
                async let artistsTask: Void = library.loadRecommendedUsers()
                async let tagsTask: Void = library.loadTrendingTopics()
                _ = await (feedTask, artistsTask, tagsTask)
            case .illustration:
                async let feedTask: Void = library.loadDiscover(.illustration)
                async let tagsTask: Void = library.loadTrendingTopics()
                _ = await (feedTask, tagsTask)
            default:
                await library.loadDiscover(selected)
            }
        }
        .task(id: "\(library.isLiveMode)-\(selectedTag ?? "")") {
            await loadSelectedTagFeed()
        }
        .background(.canvas)
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private var bodyContent: some View {
        if selected == .spotlight {
            spotlightSection
        } else if selected == .novel {
            NovelFeedView()
        } else if let selectedTag, showsTagStrip {
            tagRecommendedSection(tag: selectedTag)
        } else if isLoading && activeWorks.isEmpty {
            ArtworkGridSkeleton(
                columns: columns,
                regularColumnOverride: regularColumnsOverride > 0 ? regularColumnsOverride : nil
            )
            .padding(.top, 8)
        } else if let currentError, activeWorks.isEmpty {
            ContentUnavailableView {
                Label("加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(currentError)
            } actions: {
                Button("重试") {
                    Task { await library.loadDiscover(selected, force: true) }
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("discoverRetryButton")
            }
            .padding(.vertical, 48)
        } else if selected == .manga {
            VStack(spacing: 12) {
                FeedRefreshBanner(
                    isRefreshing: (isLoading || isDoubleTapRefreshing) && !activeWorks.isEmpty,
                    errorMessage: activeWorks.isEmpty ? nil : currentError
                ) {
                    Task { await library.loadDiscover(.manga, force: true) }
                }
                mangaWatchlistBanner
                if gridEntries.isEmpty {
                    ContentUnavailableView(
                        "暂无漫画推荐内容",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text(library.isLiveMode ? "下拉刷新试试，或查看上方漫画追更列表。" : "离线示例暂未内置漫画网格，可点击上方进入漫画追更列表。")
                    )
                    .padding(.vertical, 28)
                } else {
                    GridHeading(title: "漫画", columns: $columns, regularOverride: $regularColumnsOverride)
                    ArtworkGrid(
                        works: gridEntries,
                        columns: columns,
                        regularColumnOverride: regularColumnsOverride > 0 ? regularColumnsOverride : nil,
                        isLoadingMore: library.discoverPaging.contains(.manga),
                        pagingError: library.discoverPagingError(for: .manga),
                        onLoadMore: library.isLiveMode ? {
                            Task { await library.loadMoreDiscover(.manga) }
                        } : nil
                    )
                }
            }
        } else if gridEntries.isEmpty {
            ContentUnavailableView(
                "暂无\(selected.rawValue)内容",
                systemImage: "photo.on.rectangle.angled",
                description: Text(library.isLiveMode ? "下拉刷新或切换其他分类试试。" : "当前为离线预览，仅提供插画与特辑。")
            )
            .padding(.vertical, 36)
        } else {
            FeedRefreshBanner(
                isRefreshing: (isLoading || isDoubleTapRefreshing) && !activeWorks.isEmpty,
                errorMessage: activeWorks.isEmpty ? nil : currentError
            ) {
                Task { await library.loadDiscover(selected, force: true) }
            }
            .padding(.bottom, (isLoading || isDoubleTapRefreshing || currentError != nil) && !activeWorks.isEmpty ? 10 : 0)

            if selected == .recommended {
                recommendedArtistsPreviewStrip
                    .padding(.bottom, 12)
            }

            GridHeading(
                title: selected == .recommended ? "为你推荐" : selected.rawValue,
                columns: $columns,
                regularOverride: $regularColumnsOverride
            )
            ArtworkGrid(
                works: gridEntries,
                columns: columns,
                regularColumnOverride: regularColumnsOverride > 0 ? regularColumnsOverride : nil,
                isLoadingMore: library.discoverPaging.contains(selected),
                pagingError: library.discoverPagingError(for: selected),
                onLoadMore: library.isLiveMode ? {
                    Task { await library.loadMoreDiscover(selected) }
                } : nil
            )
        }
    }

    private var mangaWatchlistBanner: some View {
        NavigationLink(value: MangaWatchlistRoute()) {
            HStack(spacing: 12) {
                Image(systemName: "books.vertical.fill")
                    .font(.title3)
                    .foregroundStyle(.indigo)
                    .frame(width: 40, height: 40)
                    .background(Color.indigo.opacity(0.14), in: .rect(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 2) {
                    Text("漫画追更列表")
                        .font(.subheadline.bold())
                    Text("查看已追更的漫画系列与最新话更新")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.primary.opacity(0.08), lineWidth: 0.6)
            }
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("openMangaWatchlistButton")
    }

    private var discoverTagStrip: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    discoverTagPill(title: "全部推荐", isSelected: selectedTag == nil, id: "discoverTag-all") {
                        selectedTag = nil
                    }
                    ForEach(library.discoverTagTopics) { topic in
                        discoverTagPill(
                            title: "#\(topic.displayName)",
                            isSelected: selectedTag == topic.tag,
                            id: "discoverTag-\(topic.tag)"
                        ) {
                            selectedTag = (selectedTag == topic.tag) ? nil : topic.tag
                        }
                    }
                }
            }
            .padding(.horizontal, horizontalInset)
        }
        .scrollIndicators(.hidden)
    }

    private func discoverTagPill(
        title: String,
        isSelected: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        ShizukuGlassPill(
            title: title,
            isSelected: isSelected,
            compact: true,
            action: action
        )
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var recommendedArtistsPreviewStrip: some View {
        let artists = library.displayedRecommendedUsers
        if !artists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("推荐画师").font(.title3.bold())
                    Spacer()
                    NavigationLink(value: RecommendedArtistsRoute()) {
                        HStack(spacing: 4) {
                            Text("查看全部")
                            Image(systemName: "chevron.right").font(.caption2.bold())
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("openRecommendedArtists")
                }
                .padding(.horizontal, horizontalInset)

                ScrollView(.horizontal) {
                    HStack(spacing: horizontalSizeClass == .regular ? 14 : 11) {
                        ForEach(artists.prefix(10)) { item in
                            NavigationLink(value: item.route) {
                                RecommendedArtistPreviewCard(
                                    item: item,
                                    isRegularWidth: horizontalSizeClass == .regular
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recommendedArtist-\(item.id)")
                        }
                    }
                    .padding(.horizontal, horizontalInset)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder
    private func tagRecommendedSection(tag: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("#\(tag) 推荐").font(.title3.bold())
                Spacer()
                NavigationLink(value: tag) {
                    HStack(spacing: 4) {
                        Text("探索更多")
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("discoverTagMoreButton")
            }
            .padding(.horizontal, 18)

            if tagLoading && tagWorks.isEmpty {
                ArtworkGridSkeleton(
                    columns: columns,
                    regularColumnOverride: regularColumnsOverride > 0 ? regularColumnsOverride : nil
                )
                .padding(.top, 4)
            } else if let tagError, tagWorks.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(tagError)
                } actions: {
                    Button("重试") { Task { await loadSelectedTagFeed() } }
                        .buttonStyle(.glass)
                }
                .padding(.vertical, 36)
            } else if tagWorks.isEmpty {
                ContentUnavailableView("暂无 #\(tag) 相关作品", systemImage: "tag")
                    .padding(.vertical, 36)
            } else {
                ArtworkGrid(works: tagWorks, columns: columns)
            }
        }
    }

    @ViewBuilder
    private var spotlightSection: some View {
        let articles = library.displayedSpotlightArticles
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pixivision 特辑").font(.title3.bold())
                Spacer()
                if !library.isLiveMode {
                    Text("离线示例").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18)

            if library.isLiveMode && library.spotlightLoading && articles.isEmpty {
                ProgressView("正在加载 Pixivision 特辑…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if library.isLiveMode, let error = library.spotlightError, articles.isEmpty {
                ContentUnavailableView {
                    Label("加载特辑失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") {
                        Task { await library.loadSpotlightArticles(force: true) }
                    }
                    .buttonStyle(.glass)
                }
                .padding(.vertical, 40)
            } else if articles.isEmpty {
                ContentUnavailableView("暂无特辑文章", systemImage: "newspaper")
                    .padding(.vertical, 40)
            } else {
                let gridCols = ShizukuGridLayout.cardListColumns(
                    paneWidth: paneWidth > 0 ? paneWidth : (horizontalSizeClass == .regular ? 860 : 390),
                    isRegularWidth: horizontalSizeClass == .regular,
                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                )
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: gridCols),
                    spacing: 14
                ) {
                    ForEach(Array(articles.enumerated()), id: \.element.id) { idx, article in
                        NavigationLink(value: article) {
                            SpotlightArticleCard(article: article)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("spotlightArticle-\(article.id)")
                        .onAppear {
                            if library.isLiveMode && idx >= max(articles.count - 3, 0) {
                                Task { await library.loadMoreSpotlightArticles() }
                            }
                        }
                    }
                }
                .padding(.horizontal, horizontalInset)

                if library.isLiveMode && library.spotlightPaging {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    @ViewBuilder
    private var footerView: some View {
        if library.isLiveMode {
            Text("已连接 Pixiv · \(library.auth.account?.name ?? "")")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        } else {
            Button(action: onOpenAccount) {
                Label("离线示例 · 登录 Pixiv 查看真实推荐", systemImage: "person.crop.circle.badge.plus")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding()
            .accessibilityIdentifier("discoverLoginPrompt")
        }
    }

    private var topBarFallback: some View {
        HStack {
            Text("发现")
                .font(.largeTitle.bold())
            Spacer()
            DiscoverTopControls(
                isSignedIn: library.isLiveMode,
                onRefresh: {
                    Task { await refreshActiveSection() }
                },
                onOpenAccount: onOpenAccount,
                onOpenSettings: onOpenSettings
            )
        }
        .padding(.horizontal, 18)
        .padding(.top, 64)
        .padding(.bottom, 8)
    }

    @MainActor
    private func performDoubleTapRefresh() async {
        guard !isDoubleTapRefreshing else { return }
        isDoubleTapRefreshing = true
        defer { isDoubleTapRefreshing = false }
        await refreshActiveSection()
    }

    @MainActor
    private func refreshActiveSection() async {
        guard library.isLiveMode else {
            if !activeWorks.isEmpty {
                index = (featuredIndex + 1) % activeWorks.count
            }
            return
        }
        if selected == .spotlight {
            await library.loadSpotlightArticles(force: true)
            await library.loadDiscover(.recommended, force: true)
            if library.discoverError[.recommended] == nil {
                index = 0
            }
        } else if selected == .novel {
            await library.loadNovels(feed: .recommended, force: true)
            await library.loadDiscover(.recommended, force: true)
            if library.discoverError[.recommended] == nil {
                index = 0
            }
        } else if selectedTag != nil {
            await loadSelectedTagFeed()
        } else {
            await library.loadDiscover(selected, force: true)
            if library.discoverError[selected] == nil {
                index = 0
            }
            if selected == .recommended {
                await library.loadRecommendedUsers(force: true)
                await library.loadTrendingTopics(force: true)
            }
        }
    }

    @MainActor
    private func loadSelectedTagFeed() async {
        guard let tag = selectedTag, !tag.isEmpty else {
            tagWorks = []
            tagError = nil
            return
        }
        tagLoading = true
        tagError = nil
        defer {
            if selectedTag == tag {
                tagLoading = false
            }
        }

        do {
            let preview = (try? await library.searchPopularPreview(term: tag)) ?? []
            let page = try await library.searchWorks(term: tag)
            guard !Task.isCancelled, selectedTag == tag else { return }
            var seen: Set<Int> = []
            tagWorks = (preview + page.works).filter { seen.insert($0.id).inserted }
        } catch is CancellationError {
            return
        } catch {
            guard selectedTag == tag else { return }
            tagError = error.localizedDescription
        }
    }
}

private struct SpotlightArticleCard: View {
    let article: SpotlightArticle

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if let thumb = article.thumbnail {
                            CroppedImage(media: thumb)
                        } else {
                            Rectangle().fill(.quaternary)
                        }
                    }

                Text(article.subcategoryLabel)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.6), in: .capsule)
                    .padding(10)
            }
            .clipped()

            VStack(alignment: .leading, spacing: 6) {
                Text(article.title)
                    .font(.headline)
                    .lineLimit(2)

                HStack {
                    if !article.publishDate.isEmpty {
                        Text(article.publishDate)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Label("阅读特辑", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(14)
        }
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
        .clipShape(.rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.quaternary, lineWidth: 0.6) }
        .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
        .contentShape(.rect(cornerRadius: 18))
    }
}

private struct DiscoverTopControls: View {
    let isSignedIn: Bool
    let onRefresh: () -> Void
    let onOpenAccount: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onRefresh) {
                Label("刷新", systemImage: "arrow.clockwise")
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("discoverRefreshButton")
            Button(action: onOpenAccount) {
                Label(
                    isSignedIn ? "Pixiv 账号" : "登录 Pixiv",
                    systemImage: isSignedIn ? "person.crop.circle.fill" : "person.crop.circle"
                )
                .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("openAccount")
            Button(action: onOpenSettings) {
                Label("设置", systemImage: "gearshape")
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("openSettings")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .padding(.horizontal, 4)
        .glassEffect()
    }
}

private struct FeaturedArtwork: View {
    let works: [Artwork]
    @Binding var index: Int
    let isLiveMode: Bool
    let isWideHero: Bool
    let onRefresh: () -> Void
    let onOpenAccount: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        let work = works[index]
        Group {
            if isWideHero {
                wideHeroBody(work: work)
            } else {
                compactHeroBody(work: work)
            }
        }
        .background {
            CroppedImage(media: work.media)
                .id(work.media)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: isWideHero ? 0.22 : 0.32),
                            .init(color: Color.canvas.opacity(0.83), location: 0.62),
                            .init(color: Color.canvas, location: isWideHero ? 0.94 : 0.87)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .backgroundExtensionEffect()
        }
        .contentShape(.rect)
        .artworkImageContextMenu(work: work)
    }

    private func wideHeroBody(work: Artwork) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                DiscoverTopControls(
                    isSignedIn: isLiveMode,
                    onRefresh: onRefresh,
                    onOpenAccount: onOpenAccount,
                    onOpenSettings: onOpenSettings
                )
            }

            Spacer(minLength: 32)

            HStack(alignment: .bottom, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(isLiveMode ? "Pixiv 推荐 · 插画" : "今日推荐 · 插画", systemImage: "circle.fill")
                        .font(.footnote.weight(.medium))
                        .labelStyle(SpotLabel())

                    Text(work.title)
                        .font(.largeTitle.bold())
                        .lineLimit(2)
                        .accessibilityIdentifier("featuredArtworkTitle")

                    HStack(spacing: 8) {
                        Avatar(work: work, size: 26)
                        Text(work.artist).fontWeight(.semibold)
                        if !work.date.isEmpty {
                            Text("·  \(work.date)").foregroundStyle(.secondary)
                        }
                        if work.pageCount > 1 {
                            Text("·  \(work.pageCount)P").foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)

                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            NavigationLink(value: work) {
                                Label("查看作品", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(.headline)
                                    .frame(maxWidth: 220, minHeight: 48)
                                    .foregroundStyle(.canvas)
                                    .shizukuGlassCapsule(interactive: true, prominent: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("openFeatured")

                            BookmarkButton(work: work)
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(alignment: .bottom, spacing: 12) {
                    if works.count > 1 {
                        VStack(spacing: 6) {
                            ForEach(works.indices.prefix(3), id: \.self) { i in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        index = i
                                    }
                                } label: {
                                    CroppedImage(media: works[i].media)
                                        .frame(width: 36, height: 48)
                                        .clipShape(.rect(cornerRadius: 7))
                                        .padding(2)
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 9)
                                                .stroke(.primary, lineWidth: i == index ? 2 : 0)
                                        }
                                        .frame(minWidth: 44, minHeight: 52)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(works[i].title)
                                .accessibilityIdentifier("featuredThumb-\(i)")
                            }
                        }
                    }

                    NavigationLink(value: work) {
                        CroppedImage(media: work.media)
                            .frame(width: 144, height: 192)
                            .clipShape(.rect(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                            }
                            .overlay(alignment: .topTrailing) {
                                if work.pageCount > 1 {
                                    Text("\(work.pageCount)P")
                                        .font(.caption2.bold()).monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(.black.opacity(0.55), in: .capsule)
                                        .padding(8)
                                }
                            }
                            .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("预览 \(work.title)")
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
        .padding(.bottom, 16)
        .frame(minHeight: 356)
    }

    private func compactHeroBody(work: Artwork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                DiscoverTopControls(
                    isSignedIn: isLiveMode,
                    onRefresh: onRefresh,
                    onOpenAccount: onOpenAccount,
                    onOpenSettings: onOpenSettings
                )
            }
            Spacer(minLength: 46)
            HStack(alignment: .bottom) {
                Label(isLiveMode ? "Pixiv 推荐 · 插画" : "今日推荐 · 插画", systemImage: "circle.fill")
                    .font(.footnote.weight(.medium)).labelStyle(SpotLabel())
                Spacer()
                HStack(spacing: 0) {
                    ForEach(works.indices.prefix(3), id: \.self) { i in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                index = i
                            }
                        } label: {
                            CroppedImage(media: works[i].media)
                                .frame(width: 29, height: 39)
                                .clipShape(.rect(cornerRadius: 6))
                                .padding(2)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(.primary, lineWidth: i == index ? 2 : 0)
                                }
                                .frame(width: 44, height: 46).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(works[i].title)
                        .accessibilityIdentifier("featuredThumb-\(i)")
                    }
                }
            }
            Text(work.title)
                .font(.largeTitle.bold())
                .lineLimit(2)
                .accessibilityIdentifier("featuredArtworkTitle")
            HStack {
                Avatar(work: work, size: 24)
                Text(work.artist).fontWeight(.semibold)
                if !work.date.isEmpty {
                    Text("·  \(work.date)").foregroundStyle(.secondary)
                }
            }.font(.subheadline)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    NavigationLink(value: work) {
                        Label("查看作品", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(.canvas)
                            .shizukuGlassCapsule(interactive: true, prominent: true)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("openFeatured")
                    BookmarkButton(work: work)
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 18).padding(.top, 64).padding(.bottom, 8)
        .frame(minHeight: 398)
    }
}

private struct RecommendedArtistPreviewCard: View {
    let item: UserPreviewItem
    let isRegularWidth: Bool

    private static let cardShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        let previews = Array(item.works.prefix(2))
        if !previews.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 1.5) {
                    ForEach(previews) { work in
                        CroppedImage(media: work.media)
                            .frame(maxWidth: .infinity)
                            .frame(height: isRegularWidth ? 92 : 76)
                    }
                }
                .clipped()

                HStack(spacing: 8) {
                    avatarView(size: isRegularWidth ? 32 : 28)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(isRegularWidth ? .subheadline.weight(.bold) : .footnote.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(item.works.count) 精选")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
            }
            .frame(width: isRegularWidth ? 204 : 162, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(Self.cardShape)
            .overlay {
                Self.cardShape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
            .contentShape(Self.cardShape)
        } else {
            VStack(spacing: 8) {
                avatarView(size: 52)
                Text(item.name)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(width: 106)
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(Self.cardShape)
            .overlay {
                Self.cardShape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.6)
            }
            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
            .contentShape(Self.cardShape)
        }
    }

    private func avatarView(size: CGFloat) -> some View {
        Group {
            if let avatar = item.avatar {
                CroppedImage(media: avatar)
            } else {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Text(String(item.name.prefix(1)))
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(.primary.opacity(0.10), lineWidth: 0.6) }
    }
}

private struct SpotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(.pink)
            configuration.title
        }
    }
}
