import SwiftUI

struct NovelReaderView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library

    let initialNovel: NovelItem

    @State private var activeNovel: NovelItem
    @State private var document: NovelDocument?
    @State private var seriesChapters: [NovelItem] = []
    @State private var currentPage = 0
    @State private var isLoading = false
    @State private var errorMessage: String?

    @State private var showTypographySheet = false
    @State private var showSeriesSheet = false
    @State private var linkedArtwork: Artwork?
    @State private var lookupError: String?

    @AppStorage("novel.reader.fontSize") private var fontSize: Double = 18
    @AppStorage("novel.reader.lineSpacing") private var lineSpacing: Double = 9
    @AppStorage("novel.reader.theme") private var themeRaw: String = NovelReaderTheme.system.rawValue
    @AppStorage("novel.reader.columns") private var columnModeRaw: String = NovelColumnMode.automatic.rawValue

    init(novel: NovelItem) {
        self.initialNovel = novel
        _activeNovel = State(initialValue: novel)
    }

    private var theme: NovelReaderTheme {
        NovelReaderTheme(rawValue: themeRaw) ?? .system
    }

    private var columnMode: NovelColumnMode {
        NovelColumnMode(rawValue: columnModeRaw) ?? .automatic
    }

    private var pageCount: Int {
        max(document?.pages.count ?? 1, 1)
    }

    private var safePageIndex: Int {
        min(max(currentPage, 0), pageCount - 1)
    }

    private var currentChapterIndex: Int? {
        seriesChapters.firstIndex(where: { $0.id == activeNovel.id })
    }

    private var previousChapter: NovelItem? {
        guard let idx = currentChapterIndex, idx > 0 else { return nil }
        return seriesChapters[idx - 1]
    }

    private var nextChapter: NovelItem? {
        guard let idx = currentChapterIndex, idx + 1 < seriesChapters.count else { return nil }
        return seriesChapters[idx + 1]
    }

    private var readerBackground: Color {
        switch theme {
        case .system: Color(uiColor: .systemBackground)
        case .sepia: Color(red: 0.96, green: 0.93, blue: 0.86)
        case .dark: Color(red: 0.09, green: 0.09, blue: 0.11)
        }
    }

    private var readerForeground: Color {
        switch theme {
        case .system: .primary
        case .sepia: Color(red: 0.22, green: 0.17, blue: 0.12)
        case .dark: Color(white: 0.90)
        }
    }

    var body: some View {
        GeometryReader { viewport in
            let bookLayout = ShizukuNovelBookLayout(
                viewport: viewport.size,
                preferred: columnMode,
                fontSize: fontSize,
                isRegularWidth: horizontalSizeClass == .regular,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            )

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Color.clear.frame(height: 1).id("reader-top")

                        if bookLayout.columns == 2 {
                            HStack {
                                Text(activeNovel.series?.title ?? activeNovel.title)
                                    .lineLimit(1)
                                Spacer()
                                Text(activeNovel.authorName)
                                    .lineLimit(1)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        novelHeader

                        Divider()

                        if isLoading && document == nil {
                            ProgressView("正在加载小说正文…")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 72)
                        } else if let errorMessage, document == nil {
                            ContentUnavailableView {
                                Label("正文加载失败", systemImage: "exclamationmark.triangle")
                            } description: {
                                Text(errorMessage)
                            } actions: {
                                Button("重试") { Task { await loadNovel(activeNovel) } }
                                    .buttonStyle(.glass)
                            }
                            .padding(.vertical, 48)
                        } else if let document {
                            let blocks = document.pages.indices.contains(safePageIndex) ? document.pages[safePageIndex] : []
                            if bookLayout.columns == 2 && blocks.count > 1 {
                                let split = splitBlocksIntoTwoColumns(blocks)
                                HStack(alignment: .top, spacing: bookLayout.columnGap) {
                                    VStack(alignment: .leading, spacing: 16) {
                                        ForEach(Array(split.left.enumerated()), id: \.offset) { _, block in
                                            renderBlock(block) { targetPage in
                                                goToPage(targetPage - 1, scrollProxy: proxy)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    VStack(alignment: .leading, spacing: 16) {
                                        ForEach(Array(split.right.enumerated()), id: \.offset) { _, block in
                                            renderBlock(block) { targetPage in
                                                goToPage(targetPage - 1, scrollProxy: proxy)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .accessibilityIdentifier("novelReaderBody")
                            } else {
                                VStack(alignment: .leading, spacing: 16) {
                                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                                        renderBlock(block) { targetPage in
                                            goToPage(targetPage - 1, scrollProxy: proxy)
                                        }
                                    }
                                }
                                .accessibilityIdentifier("novelReaderBody")
                            }

                            if pageCount > 1 {
                                pageNavigationBar(scrollProxy: proxy)
                                    .padding(.top, 12)
                            }

                            if previousChapter != nil || nextChapter != nil {
                                chapterNavigationBar(scrollProxy: proxy)
                                    .padding(.top, 8)
                            }
                        }
                    }
                    .padding(.horizontal, bookLayout.outerHorizontalPadding)
                    .padding(.vertical, horizontalSizeClass == .regular ? 24 : 16)
                }
                .background(readerBackground)
                .foregroundStyle(readerForeground)
            }
        }
        .navigationTitle(activeNovel.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if activeNovel.series != nil {
                    Button("系列目录", systemImage: "list.bullet") {
                        showSeriesSheet = true
                    }
                    .accessibilityIdentifier("novelSeriesTOCButton")
                    .popover(
                        isPresented: Binding(
                            get: { horizontalSizeClass == .regular && showSeriesSheet },
                            set: { if !$0 { showSeriesSheet = false } }
                        )
                    ) {
                        NovelSeriesTOCSheet(
                            seriesTitle: activeNovel.series?.title ?? "系列目录",
                            chapters: seriesChapters,
                            currentNovelID: activeNovel.id
                        ) { chosen in
                            activeNovel = chosen
                            showSeriesSheet = false
                        }
                        .frame(width: 360, height: 460)
                    }
                }

                Button("排版设置", systemImage: "textformat.size") {
                    showTypographySheet = true
                }
                .accessibilityIdentifier("novelTypographyButton")
                .popover(
                    isPresented: Binding(
                        get: { horizontalSizeClass == .regular && showTypographySheet },
                        set: { if !$0 { showTypographySheet = false } }
                    )
                ) {
                    NovelTypographySheet(
                        fontSize: $fontSize,
                        lineSpacing: $lineSpacing,
                        themeRaw: $themeRaw,
                        columnModeRaw: $columnModeRaw,
                        showsColumnPicker: true
                    )
                    .frame(width: 360, height: 390)
                }

                Button {
                    library.toggleNovelBookmark(activeNovel)
                } label: {
                    Image(systemName: library.isNovelBookmarked(activeNovel) ? "heart.fill" : "heart")
                        .foregroundStyle(library.isNovelBookmarked(activeNovel) ? .pink : .primary)
                }
                .accessibilityLabel(library.isNovelBookmarked(activeNovel) ? "取消小说收藏" : "收藏小说")
                .accessibilityIdentifier("novelBookmarkButton")

                ShareLink(item: activeNovel.pixivWebURL) {
                    Label("分享小说", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { horizontalSizeClass != .regular && showTypographySheet },
                set: { if !$0 { showTypographySheet = false } }
            )
        ) {
            NovelTypographySheet(
                fontSize: $fontSize,
                lineSpacing: $lineSpacing,
                themeRaw: $themeRaw,
                columnModeRaw: $columnModeRaw,
                showsColumnPicker: false
            )
            .presentationDetents([.medium])
        }
        .sheet(
            isPresented: Binding(
                get: { horizontalSizeClass != .regular && showSeriesSheet },
                set: { if !$0 { showSeriesSheet = false } }
            )
        ) {
            NovelSeriesTOCSheet(
                seriesTitle: activeNovel.series?.title ?? "系列目录",
                chapters: seriesChapters,
                currentNovelID: activeNovel.id
            ) { chosen in
                activeNovel = chosen
                showSeriesSheet = false
            }
            .presentationDetents([.medium, .large])
        }
        .navigationDestination(item: $linkedArtwork) { ArtworkDetail(work: $0) }
        .task(id: activeNovel.id) {
            await loadNovel(activeNovel)
        }
        .onChange(of: currentPage) { _, next in
            library.saveNovelPage(next, for: activeNovel.id)
        }
        .alert(
            "无法打开插图",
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

    private var novelHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let series = activeNovel.series {
                Button {
                    showSeriesSheet = true
                } label: {
                    Label(series.title, systemImage: "books.vertical")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.indigo.opacity(0.14), in: .capsule)
                        .foregroundStyle(.indigo)
                }
                .buttonStyle(.plain)
            }

            Text(activeNovel.title)
                .font(.title2.bold())
                .accessibilityIdentifier("novelReaderTitle")

            HStack(spacing: 10) {
                NavigationLink(value: activeNovel.authorRoute) {
                    HStack(spacing: 6) {
                        if let avatar = activeNovel.authorAvatar {
                            CroppedImage(media: avatar)
                                .frame(width: 24, height: 24)
                                .clipShape(.circle)
                        }
                        Text(activeNovel.authorName)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(activeNovel.textLength) 字 · 第 \(safePageIndex + 1)/\(pageCount) 页")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("novelPageIndicator")
            }
        }
    }

    @ViewBuilder
    private func renderBlock(
        _ block: NovelDocument.Block,
        onJumpPage: @escaping (Int) -> Void
    ) -> some View {
        switch block {
        case let .chapter(title):
            Text(title)
                .font(.system(size: fontSize + 3, weight: .bold))
                .padding(.top, 8)
                .padding(.bottom, 2)

        case let .text(attributed):
            Text(attributed)
                .font(.system(size: fontSize))
                .lineSpacing(lineSpacing)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case let .jump(page):
            Button {
                onJumpPage(page)
            } label: {
                Label("跳转到第 \(page) 页", systemImage: "arrow.right.circle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .shizukuGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)

        case let .image(url, artworkID):
            VStack(spacing: 6) {
                if let url {
                    FullArtworkImage(media: .remote(preview: url, full: url))
                        .clipShape(.rect(cornerRadius: 12))
                } else if let artworkID, let sample = library.catalog.works.first(where: { $0.id == artworkID }) {
                    FullArtworkImage(media: sample.media)
                        .clipShape(.rect(cornerRadius: 12))
                }

                if let artworkID {
                    Button {
                        Task { await openEmbeddedArtwork(id: artworkID) }
                    } label: {
                        Label("查看内嵌插画 #\(artworkID)", systemImage: "photo")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("novelInlineArtwork-\(artworkID)")
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func pageNavigationBar(scrollProxy: ScrollViewProxy) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack {
                Button {
                    goToPage(safePageIndex - 1, scrollProxy: scrollProxy)
                } label: {
                    Label("上一页", systemImage: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .shizukuGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(safePageIndex == 0)
                .accessibilityIdentifier("novelPrevPageButton")

                Spacer()

                Text("\(safePageIndex + 1) / \(pageCount)")
                    .font(.subheadline.bold())
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    goToPage(safePageIndex + 1, scrollProxy: scrollProxy)
                } label: {
                    Label("下一页", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .shizukuGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(safePageIndex + 1 >= pageCount)
                .accessibilityIdentifier("novelNextPageButton")
            }
        }
    }

    private func chapterNavigationBar(scrollProxy: ScrollViewProxy) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                if let prev = previousChapter {
                    Button {
                        activeNovel = prev
                        withAnimation { scrollProxy.scrollTo("reader-top", anchor: .top) }
                    } label: {
                        Label("上一话", systemImage: "chevron.backward.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .shizukuGlassCapsule(interactive: true)
                    }
                    .buttonStyle(.plain)
                }

                if let next = nextChapter {
                    Button {
                        activeNovel = next
                        withAnimation { scrollProxy.scrollTo("reader-top", anchor: .top) }
                    } label: {
                        Label("下一话", systemImage: "chevron.forward.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(.canvas)
                            .shizukuGlassCapsule(interactive: true, prominent: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("novelNextChapterButton")
                }
            }
        }
    }

    private func goToPage(_ index: Int, scrollProxy: ScrollViewProxy) {
        let clamped = min(max(index, 0), pageCount - 1)
        currentPage = clamped
        withAnimation(.snappy) {
            scrollProxy.scrollTo("reader-top", anchor: .top)
        }
    }

    @MainActor
    private func loadNovel(_ novel: NovelItem) async {
        isLoading = true
        errorMessage = nil
        document = nil
        defer { isLoading = false }

        do {
            async let docTask = library.loadNovelDocument(novelID: novel.id)
            async let seriesTask: [NovelItem] = {
                guard let seriesID = novel.series?.id else { return [] }
                return (try? await library.loadNovelSeries(seriesID: seriesID)) ?? []
            }()

            let loadedDoc = try await docTask
            document = loadedDoc
            let saved = library.savedNovelPage(for: novel.id)
            currentPage = min(max(saved, 0), max(loadedDoc.pages.count - 1, 0))
            let chapters = await seriesTask
            if !chapters.isEmpty {
                seriesChapters = chapters
            }
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func splitBlocksIntoTwoColumns(
        _ blocks: [NovelDocument.Block]
    ) -> (left: [NovelDocument.Block], right: [NovelDocument.Block]) {
        func weight(of block: NovelDocument.Block) -> Int {
            switch block {
            case let .chapter(title): max(40, title.count * 2)
            case let .text(attributed): max(30, attributed.characters.count)
            case .jump: 40
            case .image: 260
            }
        }

        let total = blocks.reduce(0) { $0 + weight(of: $1) }
        var accumulated = 0
        var splitIndex = max(1, blocks.count / 2)
        for (idx, block) in blocks.enumerated() {
            accumulated += weight(of: block)
            if accumulated >= total / 2 && idx + 1 < blocks.count {
                splitIndex = idx + 1
                break
            }
        }
        // Never leave a chapter heading orphaned alone in the left column.
        if splitIndex == 1, blocks.count >= 3, case .chapter = blocks[0] {
            splitIndex = 2
        }
        return (Array(blocks[..<splitIndex]), Array(blocks[splitIndex...]))
    }

    @MainActor
    private func openEmbeddedArtwork(id: Int) async {
        do {
            linkedArtwork = try await library.lookupArtwork(id: id)
        } catch is CancellationError {
            return
        } catch {
            lookupError = error.localizedDescription
        }
    }
}

private struct NovelTypographySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var fontSize: Double
    @Binding var lineSpacing: Double
    @Binding var themeRaw: String
    @Binding var columnModeRaw: String
    var showsColumnPicker: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("外观主题") {
                    Picker("主题", selection: $themeRaw) {
                        ForEach(NovelReaderTheme.allCases) { theme in
                            Text(theme.rawValue).tag(theme.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("novelThemePicker")
                }

                if showsColumnPicker {
                    Section("iPad 图书分栏") {
                        Picker("排版栏数", selection: $columnModeRaw) {
                            ForEach(NovelColumnMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("novelColumnModePicker")
                    }
                }

                Section("字号与行距") {
                    HStack {
                        Text("字号")
                        Spacer()
                        Text("\(Int(fontSize)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $fontSize, in: 14...26, step: 1)

                    HStack {
                        Text("行距")
                        Spacer()
                        Text("\(Int(lineSpacing)) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $lineSpacing, in: 4...18, step: 1)
                }
            }
            .navigationTitle("阅读排版")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("closeTypographySheet")
                }
            }
        }
    }
}

private struct NovelSeriesTOCSheet: View {
    @Environment(\.dismiss) private var dismiss
    let seriesTitle: String
    let chapters: [NovelItem]
    let currentNovelID: Int
    let onSelect: (NovelItem) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if chapters.isEmpty {
                    ContentUnavailableView("暂无系列目录", systemImage: "books.vertical")
                } else {
                    List(Array(chapters.enumerated()), id: \.element.id) { idx, chapter in
                        Button {
                            onSelect(chapter)
                        } label: {
                            HStack(spacing: 12) {
                                Text("\(idx + 1)")
                                    .font(.caption.bold())
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(chapter.title)
                                        .font(.subheadline.weight(chapter.id == currentNovelID ? .bold : .regular))
                                        .foregroundStyle(.primary)
                                    Text("\(chapter.textLength) 字 · \(chapter.date)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if chapter.id == currentNovelID {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("novelChapter-\(chapter.id)")
                    }
                }
            }
            .navigationTitle(seriesTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
