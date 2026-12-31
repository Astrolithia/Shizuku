import SwiftUI
import UIKit

struct ArtworkDetail: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(LocalRecordsStore.self) private var records
    @Environment(\.pixivImageLoader) private var loader

    let work: Artwork

    @State private var currentPage = 0
    @State private var viewerPresentation: ViewerRequest?
    @State private var showCommentsSheet = false
    @State private var showBookmarkEditor = false
    @State private var pendingArtistRoute: ArtistRoute?
    @State private var commentCount: Int?
    @State private var related: [Artwork] = []
    @State private var loadingRelated = false
    @State private var expandCaption = false
    @State private var inspectorTab: InspectorTab = .related
    @State private var useVerticalStrip = false
    @State private var pullDownDistance: CGFloat = 0
    @State private var peakPullDownDistance: CGFloat = 0
    @State private var isScrollInteracting = false
    @State private var didTriggerPullViewer = false
    @State private var wasPullArmed = false
    @State private var pullArmedHapticTick = 0

    private enum InspectorTab: String, CaseIterable, Identifiable {
        case related = "相关作品"
        case comments = "评论"

        var id: String { rawValue }
    }

    private struct ViewerRequest: Identifiable {
        let id = UUID()
        let page: Int
    }

    private var pages: [ArtworkMedia] {
        work.allPages
    }

    private var parsedCaption: AttributedString? {
        PixivHTMLParser.attributedCaption(from: work.caption)
    }

    var body: some View {
        GeometryReader { proxy in
            let isSplit = ShizukuGridLayout.usesSplitDetail(
                paneWidth: proxy.size.width,
                isRegularWidth: horizontalSizeClass == .regular,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            )

            Group {
                if isSplit {
                    splitDetailLayout(totalWidth: proxy.size.width)
                } else {
                    compactDetailLayout(containerSize: proxy.size)
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pullArmedHapticTick)
        .task(id: "\(library.isLiveMode)-\(work.id)") {
            currentPage = 0
            expandCaption = false
            inspectorTab = .related
            records.recordVisit(work)
            loadingRelated = true
            async let relatedTask = library.relatedWorks(for: work)
            async let commentTask = try? library.loadComments(for: work.id)
            related = await relatedTask
            commentCount = await commentTask?.totalComments
            loadingRelated = false
        }
        .background(.canvas).ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                saveToolbarButton
                ShareLink(item: work.pixivWebURL) {
                    Label("分享", systemImage: "square.and.arrow.up")
                }
                if !work.isUgoira {
                    Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") {
                        viewerPresentation = ViewerRequest(page: currentPage)
                    }
                    .accessibilityIdentifier("detailFullscreenButton")
                }
                Menu {
                    Button("屏蔽此作品", systemImage: "eye.slash", role: .destructive) {
                        settings.blockArtwork(id: work.id)
                        showToast("已屏蔽作品 #\(work.id)")
                    }
                    Button("屏蔽画师「\(work.artist)」", systemImage: "person.slash", role: .destructive) {
                        settings.blockArtist(id: work.artistID, name: work.artist)
                        showToast("已屏蔽画师「\(work.artist)」")
                    }
                    if let firstTag = work.tags.first {
                        Button("屏蔽标签 #\(firstTag)", systemImage: "tag.slash") {
                            settings.addBlockedTag(firstTag)
                            showToast("已屏蔽标签 #\(firstTag)")
                        }
                    }
                } label: {
                    Label("更多操作", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("detailMoreMenu")
            }
        }
        .fullScreenCover(item: $viewerPresentation) { request in
            ArtworkViewerView(
                work: work,
                initialPage: request.page,
                onPageChange: { nextPage in
                    if currentPage != nextPage {
                        currentPage = nextPage
                    }
                }
            )
        }
        .sheet(isPresented: $showCommentsSheet, onDismiss: {
            Task {
                commentCount = (try? await library.loadComments(for: work.id))?.totalComments
            }
        }) {
            CommentsSheet(work: work) { route in
                pendingArtistRoute = route
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBookmarkEditor) {
            BookmarkEditorSheet(work: work) { message in
                showToast(message)
            }
            .presentationDetents([.medium, .large])
        }
        .navigationDestination(item: $pendingArtistRoute) { route in
            ArtistProfileView(route: route)
        }
    }

    private var pullToViewerEnabled: Bool {
        !work.isUgoira && viewerPresentation == nil
    }

    private var pullToViewerState: DetailPullToViewerState {
        DetailPullToViewerEngine.evaluate(
            pullDistance: pullDownDistance,
            isInteracting: isScrollInteracting,
            isEnabled: pullToViewerEnabled && !didTriggerPullViewer
        )
    }

    private func compactDetailLayout(containerSize: CGSize) -> some View {
        let safeIndex = min(currentPage, max(pages.count - 1, 0))
        return ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: -26) {
                    heroMediaSection(containerSize: containerSize)
                        .scaleEffect(
                            reduceMotion || work.isUgoira
                                ? 1
                                : 1 + min(0.06, pullDownDistance / 1800),
                            anchor: .bottom
                        )

                    VStack(alignment: .leading, spacing: 16) {
                        headerSection
                        badgesSection
                        ArtistRow(work: work)

                        if let parsedCaption {
                            captionSection(parsedCaption)
                        }

                        if pages.count > 1 && !work.isUgoira {
                            pagesPreviewStrip
                        }

                        socialActionsRow

                        Divider()

                        if !work.tags.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 22) {
                                    ForEach(work.tags, id: \.self) { tag in
                                        NavigationLink("#\(tag)", value: tag).font(.subheadline.bold())
                                    }
                                }.frame(minHeight: 44)
                            }.scrollIndicators(.hidden)
                        }

                        Text("相关作品").font(.title3.bold())
                    }
                    .padding(20)
                    .background(.regularMaterial, in: .rect(cornerRadius: 26))
                    .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.quaternary) }
                }

                if loadingRelated && related.isEmpty {
                    ProgressView()
                        .padding(.vertical, 32)
                } else if !related.isEmpty {
                    ArtworkGrid(works: related)
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, newPull in
                pullDownDistance = newPull
                guard pullToViewerEnabled, !didTriggerPullViewer else { return }
                if isScrollInteracting {
                    peakPullDownDistance = max(peakPullDownDistance, newPull)
                }
                let evaluated = DetailPullToViewerEngine.evaluate(
                    pullDistance: newPull,
                    isInteracting: isScrollInteracting,
                    isEnabled: true
                )
                switch evaluated {
                case .armed:
                    if !wasPullArmed {
                        wasPullArmed = true
                        pullArmedHapticTick += 1
                    }
                case .triggered:
                    if !wasPullArmed {
                        wasPullArmed = true
                        pullArmedHapticTick += 1
                    }
                    didTriggerPullViewer = true
                    peakPullDownDistance = 0
                    viewerPresentation = ViewerRequest(page: safeIndex)
                case .idle, .pulling:
                    if newPull < DetailPullToViewerEngine.armThreshold * 0.75 {
                        wasPullArmed = false
                    }
                }
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                if newPhase == .interacting {
                    isScrollInteracting = true
                    didTriggerPullViewer = false
                    wasPullArmed = false
                    peakPullDownDistance = pullDownDistance
                } else if oldPhase == .interacting {
                    isScrollInteracting = false
                    if !didTriggerPullViewer,
                       DetailPullToViewerEngine.shouldOpenOnRelease(
                           peakPullDistance: peakPullDownDistance,
                           isEnabled: pullToViewerEnabled
                       ) {
                        didTriggerPullViewer = true
                        viewerPresentation = ViewerRequest(page: safeIndex)
                    }
                    peakPullDownDistance = 0
                    wasPullArmed = false
                } else if newPhase == .idle {
                    isScrollInteracting = false
                    didTriggerPullViewer = false
                    peakPullDownDistance = 0
                    wasPullArmed = false
                }
            }

            if case .idle = pullToViewerState {
                EmptyView()
            } else {
                pullToViewerCue(state: pullToViewerState)
                    .padding(.top, 96)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: pullToViewerState)
    }

    private func pullToViewerCue(state: DetailPullToViewerState) -> some View {
        let isArmed: Bool = switch state {
        case .armed, .triggered: true
        case .idle, .pulling: false
        }
        return HStack(spacing: 6) {
            Image(systemName: isArmed ? "arrow.up.left.and.arrow.down.right" : "arrow.down")
                .font(.caption.bold())
            Text(isArmed ? "松手打开大图" : "继续下拉查看原图")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(isArmed ? Color.canvas : Color.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .shizukuGlassCapsule(interactive: false, prominent: isArmed)
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        .accessibilityIdentifier("detailPullToViewerCue")
    }

    /// iPadOS / wide-window split layout inspired by PixEz (`IllustRowPage`),
    /// Hanairo's ambient gallery stage, and Shiori's two-column detail dossier.
    private func splitDetailLayout(totalWidth: CGFloat) -> some View {
        let inspectorWidth = min(420, max(360, totalWidth * 0.34))
        let safeIndex = min(currentPage, max(pages.count - 1, 0))

        return HStack(spacing: 0) {
            ZStack {
                Color.canvas
                CroppedImage(media: pages[safeIndex])
                    .blur(radius: 56)
                    .opacity(0.20)
                    .ignoresSafeArea()

                if work.isUgoira {
                    ScrollView {
                        UgoiraPlayerView(
                            work: work,
                            onSaveFrame: { frameImage in
                                Task { await saveFrame(frameImage) }
                            },
                            onSaveCover: {
                                Task { await saveCurrentPage() }
                            }
                        )
                        .clipShape(.rect(cornerRadius: 16))
                        .padding(28)
                    }
                    .padding(.top, 52)
                } else if useVerticalStrip && pages.count > 1 {
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(Array(pages.enumerated()), id: \.offset) { idx, media in
                                Button {
                                    viewerPresentation = ViewerRequest(page: idx)
                                } label: {
                                    FullArtworkImage(media: media)
                                        .clipShape(.rect(cornerRadius: 14))
                                        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .artworkImageContextMenu(
                                    work: work,
                                    pageIndex: idx,
                                    showBookmarkAction: false,
                                    onOpenFullscreen: {
                                        viewerPresentation = ViewerRequest(page: idx)
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 28)
                        .padding(.top, 72)
                        .padding(.bottom, 96)
                    }
                } else if pages.count > 1 {
                    TabView(selection: $currentPage) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { idx, media in
                            Button {
                                viewerPresentation = ViewerRequest(page: idx)
                            } label: {
                                FullArtworkImage(media: media)
                                    .clipShape(.rect(cornerRadius: 16))
                                    .shadow(color: .black.opacity(0.20), radius: 22, y: 10)
                                    .padding(.horizontal, 28)
                                    .padding(.top, 68)
                                    .padding(.bottom, 104)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .tag(idx)
                            .accessibilityLabel("全屏查看作品")
                            .accessibilityValue(
                                ArtworkPageSelectionSemantics.heroAccessibilityValue(page: idx, total: pages.count)
                            )
                            .accessibilityHint("轻点全屏查看原图，左右滑动切换页码")
                            .accessibilityIdentifier(idx == safeIndex ? "detailHeroImage" : "detailHeroImage-\(idx)")
                            .artworkImageContextMenu(
                                work: work,
                                pageIndex: idx,
                                showBookmarkAction: false,
                                onOpenFullscreen: {
                                    viewerPresentation = ViewerRequest(page: idx)
                                }
                            )
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .accessibilityIdentifier("detailHeroPager")
                } else {
                    Button {
                        viewerPresentation = ViewerRequest(page: safeIndex)
                    } label: {
                        FullArtworkImage(media: pages[safeIndex])
                            .clipShape(.rect(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.20), radius: 22, y: 10)
                            .padding(.horizontal, 28)
                            .padding(.top, 68)
                            .padding(.bottom, 28)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("全屏查看作品")
                    .accessibilityHint("轻点全屏查看原图")
                    .accessibilityIdentifier("detailHeroImage")
                    .artworkImageContextMenu(
                        work: work,
                        pageIndex: safeIndex,
                        showBookmarkAction: false,
                        onOpenFullscreen: {
                            viewerPresentation = ViewerRequest(page: safeIndex)
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .bottom) {
                if pages.count > 1 && !work.isUgoira {
                    splitStageFilmstrip(safeIndex: safeIndex)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 18)
                }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerSection
                    badgesSection
                    ArtistRow(work: work)

                    if let parsedCaption {
                        captionSection(parsedCaption)
                    }

                    if !work.tags.isEmpty {
                        ScrollView(.horizontal) {
                            GlassEffectContainer(spacing: 8) {
                                HStack(spacing: 8) {
                                    ForEach(work.tags, id: \.self) { tag in
                                        NavigationLink("#\(tag)", value: tag)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .shizukuGlassCapsule(interactive: true)
                                    }
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }

                    Button {
                        showBookmarkEditor = true
                    } label: {
                        Label("编辑收藏标签与可见性", systemImage: "tag")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .foregroundStyle(.primary)
                            .shizukuGlassCapsule(interactive: true)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("editBookmarkButton")

                    Picker("详情视图", selection: $inspectorTab) {
                        Text("相关作品").tag(InspectorTab.related)
                        Text(commentCount.map { $0 > 0 ? "评论 (\($0))" : "评论" } ?? "评论")
                            .tag(InspectorTab.comments)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("detailInspectorTabPicker")

                    if inspectorTab == .related {
                        if loadingRelated && related.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                        } else if !related.isEmpty {
                            ArtworkGrid(
                                works: related,
                                columns: 2,
                                adaptiveRegularColumns: false
                            )
                            .padding(.horizontal, -15)
                        } else {
                            ContentUnavailableView("暂无相关作品", systemImage: "photo.on.rectangle")
                                .padding(.vertical, 20)
                        }
                    } else {
                        CommentsSheet(
                            work: work,
                            embedded: true,
                            onSelectArtist: { route in
                                pendingArtistRoute = route
                            },
                            onCommentCountChanged: { commentCount = $0 }
                        )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 84)
                .padding(.bottom, 28)
            }
            .frame(width: inspectorWidth)
            .background(.canvas)
        }
    }

    private func splitStageFilmstrip(safeIndex: Int) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Text(ArtworkPageSelectionSemantics.indicatorLabel(page: safeIndex, total: pages.count))
                    .font(.caption.bold()).monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .accessibilityValue(
                        ArtworkPageSelectionSemantics.indicatorAccessibilityValue(page: safeIndex, total: pages.count)
                    )
                    .accessibilityHint("多页作品页码")
                    .accessibilityIdentifier("detailPageIndicator")

                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(Array(pages.enumerated()), id: \.offset) { idx, media in
                                let isSelected = idx == safeIndex && !useVerticalStrip
                                Button {
                                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                                        currentPage = idx
                                        useVerticalStrip = false
                                    }
                                } label: {
                                    ArtworkPageThumbnailCard(
                                        media: media,
                                        pageNumber: idx + 1,
                                        isSelected: isSelected,
                                        size: CGSize(width: 36, height: 48),
                                        cornerRadius: 7,
                                        onDarkSurface: false,
                                        increasedContrast: colorSchemeContrast == .increased
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(idx)
                                .accessibilityLabel(
                                    ArtworkPageSelectionSemantics.thumbnailAccessibilityLabel(page: idx, total: pages.count)
                                )
                                .accessibilityValue(
                                    ArtworkPageSelectionSemantics.thumbnailAccessibilityValue(isSelected: isSelected)
                                )
                                .accessibilityHint(
                                    ArtworkPageSelectionSemantics.thumbnailAccessibilityHint(page: idx, isSelected: isSelected)
                                )
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                                .accessibilityIdentifier("detailPageThumb-\(idx)")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxWidth: 260)
                    .onChange(of: currentPage) { _, next in
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                            proxy.scrollTo(next, anchor: .center)
                        }
                    }
                }

                Divider().frame(height: 28)

                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { useVerticalStrip.toggle() }
                } label: {
                    Image(systemName: useVerticalStrip ? "rectangle.portrait" : "rectangle.split.1x2")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(useVerticalStrip ? "切换单页浏览" : "切换纵向长图")

                Button {
                    viewerPresentation = ViewerRequest(page: safeIndex)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("全屏翻页查看")
                .accessibilityIdentifier("openMultiPageViewer")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
        }
    }

    @ViewBuilder
    private func heroMediaSection(containerSize: CGSize) -> some View {
        if work.isUgoira {
            UgoiraPlayerView(
                work: work,
                onSaveFrame: { frameImage in
                    Task { await saveFrame(frameImage) }
                },
                onSaveCover: {
                    Task { await saveCurrentPage() }
                }
            )
        } else {
            let safeIndex = min(currentPage, max(pages.count - 1, 0))
            ZStack(alignment: .bottomTrailing) {
                if pages.count > 1 {
                    let pagerHeight = ArtworkDetailHeroLayout.pagerHeight(
                        containerWidth: containerSize.width,
                        workWidth: work.width,
                        workHeight: work.height,
                        viewportHeight: containerSize.height
                    )
                    TabView(selection: $currentPage) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { idx, media in
                            Button {
                                viewerPresentation = ViewerRequest(page: idx)
                            } label: {
                                FullArtworkImage(media: media)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .tag(idx)
                            .accessibilityLabel("全屏查看作品")
                            .accessibilityValue(
                                ArtworkPageSelectionSemantics.heroAccessibilityValue(page: idx, total: pages.count)
                            )
                            .accessibilityHint("轻点全屏查看原图，左右滑动切换页码")
                            .accessibilityIdentifier(idx == safeIndex ? "detailHeroImage" : "detailHeroImage-\(idx)")
                            .artworkImageContextMenu(
                                work: work,
                                pageIndex: idx,
                                showBookmarkAction: false,
                                onOpenFullscreen: {
                                    viewerPresentation = ViewerRequest(page: idx)
                                }
                            )
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: pagerHeight)
                    .background(.canvas)
                    .accessibilityIdentifier("detailHeroPager")
                } else {
                    Button {
                        viewerPresentation = ViewerRequest(page: safeIndex)
                    } label: {
                        FullArtworkImage(media: pages[safeIndex])
                            .frame(maxWidth: .infinity)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("全屏查看作品")
                    .accessibilityHint("轻点全屏查看原图")
                    .accessibilityIdentifier("detailHeroImage")
                    .artworkImageContextMenu(
                        work: work,
                        pageIndex: safeIndex,
                        showBookmarkAction: false,
                        onOpenFullscreen: {
                            viewerPresentation = ViewerRequest(page: safeIndex)
                        }
                    )
                }

                if pages.count > 1 {
                    Text(ArtworkPageSelectionSemantics.indicatorLabel(page: safeIndex, total: pages.count))
                        .font(.caption.bold()).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: .capsule)
                        .padding(.trailing, 16)
                        .padding(.bottom, 38)
                        .allowsHitTesting(false)
                        .accessibilityValue(
                            ArtworkPageSelectionSemantics.indicatorAccessibilityValue(page: safeIndex, total: pages.count)
                        )
                        .accessibilityHint("多页作品页码")
                        .accessibilityIdentifier("detailPageIndicator")
                }
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(work.title).font(.title.bold())
                HStack(spacing: 6) {
                    Text(primaryMetadataText)
                    Button {
                        UIPasteboard.general.string = String(work.id)
                        showToast("已复制作品 ID：\(work.id)")
                    } label: {
                        Label("ID \(work.id)", systemImage: "doc.on.doc")
                            .labelStyle(.titleOnly)
                            .underline()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("复制作品 ID \(work.id)")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            Spacer()
            BookmarkButton(work: work) {
                showBookmarkEditor = true
            }
        }
    }

    private var socialActionsRow: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showCommentsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left.and.bubble.right")
                        Text(commentCount.map { $0 > 0 ? "评论 (\($0))" : "评论" } ?? "评论")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(.primary)
                    .shizukuGlassCapsule(interactive: true)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("openCommentsButton")

                Button {
                    showBookmarkEditor = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tag")
                        Text("收藏标签与可见性")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .foregroundStyle(.primary)
                    .shizukuGlassCapsule(interactive: true)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("editBookmarkButton")
            }
        }
    }

    @ViewBuilder
    private var badgesSection: some View {
        let items = metadataBadges
        if !items.isEmpty || work.series != nil {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if let series = work.series {
                        NavigationLink(value: MangaSeriesRoute(id: series.id, title: series.title)) {
                            HStack(spacing: 4) {
                                Image(systemName: "books.vertical")
                                Text("系列：\(series.title)")
                                Image(systemName: "chevron.right").font(.caption2.bold())
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.indigo)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.indigo.opacity(0.14), in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("openMangaSeriesButton")
                    }

                    ForEach(items, id: \.label) { item in
                        Label(item.label, systemImage: item.symbol)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(item.tint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(item.tint.opacity(0.12), in: .capsule)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func captionSection(_ caption: AttributedString) -> some View {
        ExpandableCaptionView(
            caption: caption,
            collapsedLineLimit: 4,
            isExpanded: $expandCaption
        )
    }

    private var pagesPreviewStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("共 \(pages.count) 页").font(.subheadline.bold())
                Spacer()
                Button("全屏翻页查看") {
                    viewerPresentation = ViewerRequest(page: currentPage)
                }
                .font(.caption.weight(.semibold))
                .accessibilityIdentifier("openMultiPageViewer")
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { index, media in
                            let isSelected = index == currentPage
                            Button {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                                    currentPage = index
                                }
                            } label: {
                                ArtworkPageThumbnailCard(
                                    media: media,
                                    pageNumber: index + 1,
                                    isSelected: isSelected,
                                    size: CGSize(width: 62, height: 82),
                                    cornerRadius: 10,
                                    onDarkSurface: false,
                                    increasedContrast: colorSchemeContrast == .increased
                                )
                            }
                            .buttonStyle(.plain)
                            .id(index)
                            .contentShape(.contextMenuPreview, .rect(cornerRadius: 10))
                            .artworkImageContextMenu(
                                work: work,
                                pageIndex: index,
                                showBookmarkAction: false,
                                onOpenFullscreen: {
                                    viewerPresentation = ViewerRequest(page: index)
                                }
                            )
                            .accessibilityLabel(
                                ArtworkPageSelectionSemantics.thumbnailAccessibilityLabel(page: index, total: pages.count)
                            )
                            .accessibilityValue(
                                ArtworkPageSelectionSemantics.thumbnailAccessibilityValue(isSelected: isSelected)
                            )
                            .accessibilityHint(
                                ArtworkPageSelectionSemantics.thumbnailAccessibilityHint(page: index, isSelected: isSelected)
                            )
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("detailPageThumb-\(index)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .onChange(of: currentPage) { _, next in
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var saveToolbarButton: some View {
        if pages.count > 1 && !work.isUgoira {
            Menu {
                Button("保存当前页（第 \(currentPage + 1) 页）", systemImage: "square.and.arrow.down") {
                    Task { await saveCurrentPage() }
                }
                Button("保存全部 \(pages.count) 张原图", systemImage: "square.and.arrow.down.on.square") {
                    Task { await saveAllPages() }
                }
            } label: {
                if records.isSavingImage {
                    ProgressView()
                } else {
                    Label("保存原图", systemImage: "square.and.arrow.down")
                }
            }
            .disabled(records.isSavingImage)
            .accessibilityIdentifier("detailSaveButton")
        } else {
            Button {
                Task { await saveCurrentPage() }
            } label: {
                if records.isSavingImage {
                    ProgressView()
                } else {
                    Label("保存原图", systemImage: "square.and.arrow.down")
                }
            }
            .disabled(records.isSavingImage)
            .accessibilityIdentifier("detailSaveButton")
        }
    }

    private var primaryMetadataText: String {
        var parts: [String] = []
        if !work.date.isEmpty { parts.append(work.date) }
        if !library.isLiveMode { parts.append("离线示例") }
        return parts.joined(separator: "  ·  ")
    }

    private struct BadgeItem {
        let label: String
        let symbol: String
        let tint: Color
    }

    private var metadataBadges: [BadgeItem] {
        var items: [BadgeItem] = []
        if work.isUgoira {
            items.append(BadgeItem(label: "动图", symbol: "play.circle.fill", tint: .blue))
        }
        if work.xRestrict == 1 {
            items.append(BadgeItem(label: "R-18", symbol: "exclamationmark.shield.fill", tint: .red))
        } else if work.xRestrict == 2 {
            items.append(BadgeItem(label: "R-18G", symbol: "exclamationmark.shield.fill", tint: .red))
        }
        if work.isAIGenerated {
            items.append(BadgeItem(label: "AI 生成", symbol: "sparkles", tint: .purple))
        }
        if work.width > 0 && work.height > 0 {
            items.append(BadgeItem(label: "\(work.width) × \(work.height)", symbol: "aspectratio", tint: .secondary))
        }
        if work.totalViews > 0 {
            items.append(BadgeItem(label: "\(work.totalViews) 浏览", symbol: "eye", tint: .secondary))
        }
        if work.totalBookmarks > 0 {
            items.append(BadgeItem(label: "\(work.totalBookmarks) 收藏", symbol: "heart", tint: .pink))
        }
        return items
    }

    @MainActor
    private func saveCurrentPage() async {
        let safeIndex = min(currentPage, max(pages.count - 1, 0))
        guard pages.indices.contains(safeIndex) else { return }
        await records.saveImage(
            work: work,
            media: pages[safeIndex],
            pageIndex: safeIndex,
            using: loader
        )
    }

    @MainActor
    private func saveAllPages() async {
        await records.saveAllImages(work: work, using: loader)
    }

    @MainActor
    private func saveFrame(_ image: CGImage) async {
        await records.saveFrame(work: work, cgImage: image)
    }

    @MainActor
    private func showToast(_ text: String) {
        records.showToast(text)
    }
}

private struct ArtistRow: View {
    @Environment(Library.self) private var library
    let work: Artwork

    var body: some View {
        let following = library.isFollowing(work)
        let visibility = library.followVisibility(userID: work.artistID, artistName: work.artist)
        HStack {
            NavigationLink(value: ArtistRoute(work: work)) {
                HStack {
                    Avatar(work: work, size: 44)
                    Text(work.artist).font(.headline)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("openArtistProfile")

            Spacer()

            Button { library.toggleFollowing(work) } label: {
                Label(
                    following ? (visibility == .private ? "私密关注" : "已关注") : "关注",
                    systemImage: following ? (visibility == .private ? "lock.fill" : "checkmark") : "plus"
                )
                .font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(.canvas)
                .shizukuGlassCapsule(interactive: true, prominent: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("follow")
            .contextMenu {
                Button {
                    Task {
                        await library.setFollow(
                            userID: work.artistID,
                            artistName: work.artist,
                            followed: true,
                            visibility: .public
                        )
                    }
                } label: {
                    Label("公开关注", systemImage: "globe")
                }
                Button {
                    Task {
                        await library.setFollow(
                            userID: work.artistID,
                            artistName: work.artist,
                            followed: true,
                            visibility: .private
                        )
                    }
                } label: {
                    Label("非公开关注（私密）", systemImage: "lock")
                }
                if following {
                    Button(role: .destructive) {
                        Task {
                            await library.setFollow(
                                userID: work.artistID,
                                artistName: work.artist,
                                followed: false,
                                visibility: .public
                            )
                        }
                    } label: {
                        Label("取消关注", systemImage: "person.badge.minus")
                    }
                }
            }
        }
    }
}
