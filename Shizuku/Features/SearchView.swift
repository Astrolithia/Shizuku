import SwiftUI

struct SearchView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library
    @State private var query = ""
    @State private var searchMode: SearchMode = .artworks
    @State private var options = PixivSearchOptions()
    @State private var suggestions: [SearchSuggestion] = []
    @State private var showFilterSheet = false
    @State private var directArtwork: Artwork?
    @State private var directArtist: ArtistRoute?
    @State private var lookingUpArtwork = false
    @State private var lookupError: String?
    @State private var paneWidth: CGFloat = 0

    private let sampleTopics = ["夏天", "樱花", "黄昏", "蓝天", "海边", "星空"]

    private var artists: [Artwork] {
        var names: Set<String> = []
        let source = library.isLiveMode ? (library.discoverWorks[.recommended] ?? []) : library.catalog.works
        return source.filter { names.insert($0.artist).inserted }
    }

    private var displayedTopics: [TrendingTopic] {
        if library.isLiveMode, !library.trendingTopics.isEmpty {
            return Array(library.trendingTopics.prefix(12))
        }
        return sampleTopics.compactMap { tag in
            guard let work = library.catalog.works.last(where: { $0.tags.contains(tag) }) else {
                return nil
            }
            return TrendingTopic(tag: tag, displayName: tag, media: work.media)
        }
    }

    private var directIDMatch: DirectIDMatch? {
        DirectIDParser.parse(query)
    }

    var body: some View {
        ScrollView {
            Group {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    discoveryLanding
                } else {
                    activeSearchContent
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
        }
        .task(id: library.isLiveMode) {
            if library.isLiveMode {
                await library.loadTrendingTopics()
            }
        }
        .task(id: "\(query)-\(library.isLiveMode)") {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, DirectIDParser.parse(trimmed) == nil else {
                suggestions = []
                return
            }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            suggestions = await library.autocompleteTags(query: trimmed)
        }
        .background(.canvas)
        .navigationTitle("搜索")
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "作品、画师、标签、ID 或链接"
        )
        .onSubmit(of: .search) { library.remember(query) }
        .sheet(
            isPresented: Binding(
                get: { horizontalSizeClass != .regular && showFilterSheet },
                set: { if !$0 { showFilterSheet = false } }
            )
        ) {
            SearchFilterSheet(options: $options)
                .presentationDetents([.medium, .large])
        }
        .navigationDestination(item: $directArtwork) { ArtworkDetail(work: $0) }
        .navigationDestination(item: $directArtist) { ArtistProfileView(route: $0) }
        .alert(
            "直达失败",
            isPresented: Binding(
                get: { lookupError != nil },
                set: { if !$0 { lookupError = nil } }
            )
        ) {
            Button("好", role: .cancel) { lookupError = nil }
        } message: {
            Text(lookupError ?? "")
        }
    }

    private var discoveryLanding: some View {
        VStack(alignment: .leading, spacing: 15) {
            if !library.recent.isEmpty {
                HStack {
                    Text("最近搜索").font(.title3.bold())
                    Spacer()
                    Button("清除") { library.clearRecent() }.font(.subheadline)
                }.padding(.horizontal, 18)
                Chips(labels: library.recent, selected: nil, action: select)
            }

            Text("热门标签").font(.title3.bold()).padding(.horizontal, 18)

            if library.isLiveMode && library.trendingLoading && library.trendingTopics.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                let topicColumns = ShizukuGridLayout.trendingTopicColumns(
                    paneWidth: paneWidth > 0 ? paneWidth : (horizontalSizeClass == .regular ? 860 : 390),
                    isRegularWidth: horizontalSizeClass == .regular,
                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                )
                let sideInset: CGFloat = horizontalSizeClass == .regular ? 24 : 18
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: topicColumns),
                    spacing: 12
                ) {
                    ForEach(displayedTopics) { topic in
                        Button { select(topic.tag) } label: {
                            Color.clear.aspectRatio(2.2, contentMode: .fit)
                                .overlay { CroppedImage(media: topic.media) }
                                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .top, endPoint: .bottom) }
                                .overlay(alignment: .bottomLeading) {
                                    Text("#\(topic.displayName)").font(.headline).foregroundStyle(.white).padding(10).lineLimit(1)
                                }
                                .clipShape(.rect(cornerRadius: 13))
                                .contentShape(.rect(cornerRadius: 13))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("tag-\(topic.tag)")
                    }
                }.padding(.horizontal, sideInset)
            }

            if !artists.isEmpty {
                Text("推荐画师").font(.title3.bold()).padding(.horizontal, 18).padding(.top)
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(artists.prefix(12)) { artist in
                            NavigationLink(value: ArtistRoute(work: artist)) {
                                VStack {
                                    Avatar(work: artist, size: 56)
                                    Text(artist.artist).font(.caption.bold()).lineLimit(1)
                                }
                                .frame(width: 64)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 18)
                }.scrollIndicators(.hidden)
            }
        }
    }

    private var activeSearchContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let directIDMatch {
                directJumpCard(for: directIDMatch)
                    .padding(.horizontal, 16)
            }

            if !suggestions.isEmpty {
                autocompleteBar
            }

            HStack(spacing: 10) {
                Picker("搜索模式", selection: $searchMode) {
                    ForEach(SearchMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: horizontalSizeClass == .regular ? 360 : .infinity)
                .accessibilityIdentifier("searchModePicker")

                if horizontalSizeClass == .regular {
                    Spacer(minLength: 8)
                }

                if searchMode == .artworks {
                    Button {
                        showFilterSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                            Text(options.activeFilterCount > 0 ? "筛选 (\(options.activeFilterCount))" : "筛选")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(options.isDefault ? Color.primary : Color.canvas)
                        .background {
                            if options.isDefault {
                                Capsule().fill(.thinMaterial).stroke(.quaternary)
                            } else {
                                Capsule().fill(.primary)
                            }
                        }
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("openSearchFilterButton")
                    .popover(
                        isPresented: Binding(
                            get: { horizontalSizeClass == .regular && showFilterSheet },
                            set: { if !$0 { showFilterSheet = false } }
                        )
                    ) {
                        SearchFilterSheet(options: $options)
                            .frame(width: 390, height: 520)
                    }
                }
            }
            .padding(.horizontal, horizontalSizeClass == .regular ? 24 : 16)

            if searchMode == .artworks && !options.isDefault {
                activeFilterSummaryStrip
            }

            switch searchMode {
            case .artworks:
                SearchGrid(term: query, options: options)
            case .novels:
                NovelSearchList(term: query)
            case .users:
                UserSearchList(term: query)
            }
        }
        .padding(.top, 4)
    }

    private func directJumpCard(for match: DirectIDMatch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ID / 链接直达")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                switch match {
                case let .artwork(id):
                    directArtworkButton(id: id)
                case let .artist(id):
                    directArtistButton(id: id)
                case let .numeric(id):
                    directArtworkButton(id: id)
                    directArtistButton(id: id)
                }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary, lineWidth: 0.6) }
    }

    private func directArtworkButton(id: Int) -> some View {
        Button {
            Task { await openDirectArtwork(id: id) }
        } label: {
            HStack(spacing: 6) {
                if lookingUpArtwork {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "photo")
                }
                Text("直达作品 #\(id)")
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .foregroundStyle(.canvas)
            .background(.primary, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(lookingUpArtwork)
        .accessibilityIdentifier("directJumpArtwork-\(id)")
    }

    private func directArtistButton(id: Int) -> some View {
        Button {
            library.remember(query)
            directArtist = ArtistRoute(id: id, name: "画师 #\(id)", avatar: nil)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle")
                Text("直达画师 #\(id)")
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .foregroundStyle(.primary)
            .background(.thinMaterial, in: .capsule)
            .overlay { Capsule().strokeBorder(.quaternary) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("directJumpArtist-\(id)")
    }

    private var autocompleteBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(suggestions) { item in
                    Button {
                        select(item.name)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(item.displayName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.thinMaterial, in: .capsule)
                        .overlay { Capsule().strokeBorder(.quaternary, lineWidth: 0.6) }
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("autocompleteChip-\(item.name)")
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private var activeFilterSummaryStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                if options.target != .partialTag {
                    filterBadge(options.target.title)
                }
                if options.sort != .newest {
                    filterBadge(options.sort.title)
                }
                if options.aiFilter != .all {
                    filterBadge(options.aiFilter.title)
                }
                if options.mediaFilter != .all {
                    filterBadge(options.mediaFilter.title)
                }
                if options.bookmarkThreshold != .any {
                    filterBadge(options.bookmarkThreshold.title)
                }
                if let start = options.startDateParam, let end = options.endDateParam {
                    filterBadge("\(start) ~ \(end)")
                }
                Button("清除筛选") {
                    options = PixivSearchOptions()
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(.tint)
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func filterBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.thinMaterial, in: .capsule)
    }

    private func select(_ term: String) {
        query = term
        library.remember(term)
    }

    @MainActor
    private func openDirectArtwork(id: Int) async {
        guard !lookingUpArtwork else { return }
        lookingUpArtwork = true
        defer { lookingUpArtwork = false }
        do {
            let work = try await library.lookupArtwork(id: id)
            library.remember(String(id))
            directArtwork = work
        } catch is CancellationError {
            return
        } catch {
            lookupError = error.localizedDescription
        }
    }
}

struct ResultsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let term: String
    @State private var options = PixivSearchOptions()
    @State private var showFilterSheet = false

    var body: some View {
        ScrollView {
            SearchGrid(term: term, options: options)
                .padding(.top, 6)
        }
        .navigationTitle(term)
        .background(.canvas)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("筛选", systemImage: "line.3.horizontal.decrease.circle") {
                    showFilterSheet = true
                }
                .popover(
                    isPresented: Binding(
                        get: { horizontalSizeClass == .regular && showFilterSheet },
                        set: { if !$0 { showFilterSheet = false } }
                    )
                ) {
                    SearchFilterSheet(options: $options)
                        .frame(width: 390, height: 520)
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { horizontalSizeClass != .regular && showFilterSheet },
                set: { if !$0 { showFilterSheet = false } }
            )
        ) {
            SearchFilterSheet(options: $options)
                .presentationDetents([.medium, .large])
        }
    }
}

private struct SearchGrid: View {
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    let term: String
    let options: PixivSearchOptions

    private let deduplicator = SearchResultDeduplicator()

    @State private var snapshot = SearchResultDeduplicator.Snapshot.empty
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?
    @State private var pagingErrorMessage: String?

    private var searchTaskID: String {
        "\(library.isLiveMode)-\(term)-\(options.cacheKey)-\(settings.visibilityFilterKey)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if options.showPopularPreview && snapshot.hasPopularPreview {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("热门预览", systemImage: "flame.fill")
                            .font(.subheadline.bold())
                            .foregroundStyle(.orange)
                        Spacer()
                        Text("精选 \(snapshot.popularPreview.count) 项")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)

                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(snapshot.popularPreview) { work in
                                let blurReason = settings.blurReason(for: work)
                                NavigationLink(value: work) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        CroppedImage(media: work.media)
                                            .blur(radius: blurReason == nil ? 0 : 14)
                                            .overlay {
                                                if let blurReason {
                                                    Label(blurReason, systemImage: "eye.slash.fill")
                                                        .font(.caption2.bold())
                                                        .foregroundStyle(.white)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 4)
                                                        .background(.black.opacity(0.65), in: .capsule)
                                                }
                                            }
                                            .frame(width: 112, height: 146)
                                            .clipShape(.rect(cornerRadius: 12))
                                        Text(work.title)
                                            .font(.caption.bold())
                                            .lineLimit(1)
                                            .frame(width: 112, alignment: .leading)
                                        Text(work.artist)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .frame(width: 112, alignment: .leading)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("work-\(work.id)")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .scrollIndicators(.hidden)
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("popularPreviewSection")
            }

            if isLoading && !snapshot.hasPopularPreview && snapshot.results.isEmpty {
                ProgressView("正在搜索 Pixiv…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
            } else if let errorMessage, !snapshot.hasPopularPreview && snapshot.results.isEmpty {
                ContentUnavailableView {
                    Label("搜索失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await runSearch() } }
                        .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if snapshot.isCompletelyEmpty {
                ContentUnavailableView.search(text: term)
                    .padding(.vertical, 40)
            } else {
                if !snapshot.results.isEmpty {
                    ArtworkGrid(
                        works: snapshot.results,
                        isLoadingMore: isPaging,
                        onLoadMore: library.isLiveMode && snapshot.canLoadMore ? { Task { await loadMore() } } : nil
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("searchResultsGrid")
                } else if snapshot.allResultsInPreview {
                    Text("全部匹配作品已在热门预览中展示")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .accessibilityIdentifier("searchAllInPreviewNotice")
                } else if snapshot.canLoadMore {
                    VStack(spacing: 10) {
                        if isPaging {
                            ProgressView("正在加载更多结果…")
                        } else {
                            if let pagingErrorMessage {
                                Text(pagingErrorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            Button(pagingErrorMessage == nil ? "继续加载更多" : "重试加载更多") {
                                Task { await loadMore() }
                            }
                            .buttonStyle(.glass)
                            .accessibilityIdentifier("searchLoadMoreButton")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
                }

                if !snapshot.results.isEmpty, let pagingErrorMessage, snapshot.canLoadMore, !isPaging {
                    VStack(spacing: 8) {
                        Text(pagingErrorMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试加载更多") {
                            Task { await loadMore() }
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("searchPagingRetryButton")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
        .task(id: searchTaskID) {
            await runSearch()
        }
    }

    private func matchesCurrentFilters(_ work: Artwork) -> Bool {
        options.mediaFilter.matches(work) && settings.decision(for: work) != .hidden
    }

    @MainActor
    private func runSearch() async {
        let activeTaskID = searchTaskID
        snapshot = .empty
        errorMessage = nil
        pagingErrorMessage = nil
        isLoading = true
        isPaging = false
        defer { isLoading = false }

        do {
            async let searchTask = library.searchWorks(term: term, options: options)
            async let previewTask: [Artwork] = {
                guard options.showPopularPreview else { return [] }
                return (try? await library.searchPopularPreview(term: term, options: options)) ?? []
            }()

            let page = try await searchTask
            let rawPreview = await previewTask
            guard !Task.isCancelled, activeTaskID == searchTaskID else { return }

            let outcome = try await deduplicator.resolveInitialSnapshot(
                rawPreview: rawPreview,
                firstPage: page,
                showPopularPreview: options.showPopularPreview,
                matchesFilter: matchesCurrentFilters
            ) { nextURL in
                try await library.nextSearchPage(url: nextURL)
            }

            guard !Task.isCancelled, activeTaskID == searchTaskID else { return }
            snapshot = outcome.snapshot
            pagingErrorMessage = outcome.pagingErrorMessage
        } catch is CancellationError {
            return
        } catch {
            guard activeTaskID == searchTaskID else { return }
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadMore() async {
        guard snapshot.canLoadMore, !isPaging, !isLoading else { return }
        let activeTaskID = searchTaskID
        let baseSnapshot = snapshot
        isPaging = true
        pagingErrorMessage = nil
        defer { isPaging = false }

        do {
            let (updated, _) = try await deduplicator.loadNextNonEmptyPage(
                from: baseSnapshot,
                matchesFilter: matchesCurrentFilters
            ) { nextURL in
                try await library.nextSearchPage(url: nextURL)
            }
            guard !Task.isCancelled, activeTaskID == searchTaskID else { return }
            snapshot = updated
        } catch is CancellationError {
            return
        } catch {
            guard activeTaskID == searchTaskID else { return }
            pagingErrorMessage = error.localizedDescription
        }
    }
}

private struct UserSearchList: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library
    let term: String

    @State private var users: [UserPreviewItem] = []
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?
    @State private var paneWidth: CGFloat = 0

    var body: some View {
        Group {
            if isLoading && users.isEmpty {
                ProgressView("正在搜索画师…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
            } else if let errorMessage, users.isEmpty {
                ContentUnavailableView {
                    Label("搜索画师失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await runSearch() } }
                        .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if users.isEmpty {
                ContentUnavailableView("未找到相关画师", systemImage: "person.slash")
                    .padding(.vertical, 48)
            } else {
                let cols = ShizukuGridLayout.cardListColumns(
                    paneWidth: paneWidth > 0 ? paneWidth : (horizontalSizeClass == .regular ? 860 : 390),
                    isRegularWidth: horizontalSizeClass == .regular,
                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                )
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: cols),
                    spacing: 12
                ) {
                    ForEach(Array(users.enumerated()), id: \.element.id) { index, item in
                        UserPreviewCard(item: item)
                            .onAppear {
                                if index >= max(users.count - 3, 0) {
                                    Task { await loadMore() }
                                }
                            }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
                .padding(.horizontal, horizontalSizeClass == .regular ? 24 : 16)
                .padding(.bottom, 20)

                if isPaging {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
        .task(id: "\(library.isLiveMode)-\(term)") {
            await runSearch()
        }
    }

    @MainActor
    private func runSearch() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await library.searchUsers(query: term)
            users = page.users
            nextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadMore() async {
        guard let nextURL, !isPaging, !isLoading else { return }
        isPaging = true
        defer { isPaging = false }
        do {
            let page = try await library.loadNextUserConnections(url: nextURL)
            var seen = Set(users.map(\.id))
            users.append(contentsOf: page.users.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }
}

private struct NovelSearchList: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library
    let term: String

    @State private var novels: [NovelItem] = []
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?
    @State private var paneWidth: CGFloat = 0

    var body: some View {
        Group {
            if isLoading && novels.isEmpty {
                ProgressView("正在搜索小说…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
            } else if let errorMessage, novels.isEmpty {
                ContentUnavailableView {
                    Label("搜索小说失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await runSearch() } }
                        .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if novels.isEmpty {
                ContentUnavailableView("未找到相关小说", systemImage: "book.closed")
                    .padding(.vertical, 48)
            } else {
                let cols = ShizukuGridLayout.cardListColumns(
                    paneWidth: paneWidth > 0 ? paneWidth : (horizontalSizeClass == .regular ? 860 : 390),
                    isRegularWidth: horizontalSizeClass == .regular,
                    isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                )
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: cols),
                    spacing: 12
                ) {
                    ForEach(Array(novels.enumerated()), id: \.element.id) { index, item in
                        NavigationLink(value: item) {
                            NovelCard(novel: item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("searchNovel-\(item.id)")
                        .onAppear {
                            if index >= max(novels.count - 3, 0) {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
                .padding(.horizontal, horizontalSizeClass == .regular ? 24 : 16)
                .padding(.bottom, 20)

                if isPaging {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
        .task(id: "\(library.isLiveMode)-\(term)") {
            await runSearch()
        }
    }

    @MainActor
    private func runSearch() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await library.searchNovels(term: term)
            novels = page.novels
            nextURL = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func loadMore() async {
        guard let nextURL, !isPaging, !isLoading else { return }
        isPaging = true
        defer { isPaging = false }
        do {
            let page = try await library.nextNovelsPage(url: nextURL)
            var seen = Set(novels.map(\.id))
            novels.append(contentsOf: page.novels.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }
}
