import os
import QuartzCore
import SwiftUI
import UIKit

// MARK: - Swipe Decision & Performance Telemetry

enum ArtistSwipeEngine {
    static let edgeBackMargin: CGFloat = 28
    static let horizontalAxisBias: CGFloat = 1.15
    static let minVelocityToLock: CGFloat = 12
    static let commitVelocityThreshold: CGFloat = 260

    static func shouldLockHorizontal(
        velocity: CGPoint,
        startX: CGFloat,
        current: ArtistWorkType,
        edgeBackMargin: CGFloat = Self.edgeBackMargin
    ) -> Bool {
        // Always reserve the physical left edge for native navigation back pop.
        if startX < edgeBackMargin && velocity.x > 0 {
            return false
        }
        // On the leading tab (`illust`), yield right-swipes to iOS 26's full-screen interactive pop.
        if current == .illust && velocity.x > 0 {
            return false
        }
        let absX = abs(velocity.x)
        let absY = abs(velocity.y)
        return absX >= minVelocityToLock && absX > absY * horizontalAxisBias
    }

    static func dampedTranslation(
        _ rawX: CGFloat,
        current: ArtistWorkType,
        containerWidth: CGFloat
    ) -> CGFloat {
        let width = max(1, containerWidth)
        let canAdvance = (current == .illust && rawX < 0) || (current == .manga && rawX > 0)
        if canAdvance {
            let limit = width * 0.45
            return max(-limit, min(limit, rawX))
        }
        // Subtle rubber-band resistance at boundary tabs.
        let damped = rawX * 0.22
        return max(-42, min(42, damped))
    }

    static func resolvedTarget(
        current: ArtistWorkType,
        translationX: CGFloat,
        velocityX: CGFloat,
        containerWidth: CGFloat
    ) -> ArtistWorkType {
        let width = max(1, containerWidth)
        let distanceThreshold = min(64, max(36, width * 0.14))
        switch current {
        case .illust:
            if translationX < -distanceThreshold || velocityX < -commitVelocityThreshold {
                return .manga
            }
            return .illust
        case .manga:
            if translationX > distanceThreshold || velocityX > commitVelocityThreshold {
                return .illust
            }
            return .manga
        }
    }
}

struct ArtistSwipePerfSample: Equatable, Sendable {
    let source: String
    let targetType: ArtistWorkType
    let dataPreloaded: Bool
    let scrolledBeforeSwipe: Bool
    let stateCommitMs: Double
    let firstFrameMs: Double
    let settledFrameMs: Double
    let maxDragFrameDeltaMs: Double
    let dragSampleCount: Int

    var summaryText: String {
        String(
            format: "src=%@ target=%@ preloaded=%d scrolled=%d commit=%.2fms firstFrame=%.2fms settled=%.2fms maxDragDelta=%.2fms samples=%d",
            source,
            targetType.rawValue,
            dataPreloaded ? 1 : 0,
            scrolledBeforeSwipe ? 1 : 0,
            stateCommitMs,
            firstFrameMs,
            settledFrameMs,
            maxDragFrameDeltaMs,
            dragSampleCount
        )
    }
}

@MainActor
private final class ArtistSwipeFrameProbe {
    private static let logger = Logger(subsystem: "com.astrolithia.Shizuku", category: "ArtistSwipePerf")

    private var displayLink: CADisplayLink?
    private var endTimestamp: CFTimeInterval = 0
    private var commitDurationMs: Double = 0
    private var firstFrameMs: Double = 0
    private var frameCount = 0
    private var completion: ((ArtistSwipePerfSample) -> Void)?

    private var currentSource = "swipe"
    private var currentTarget: ArtistWorkType = .illust
    private var currentPreloaded = false
    private var currentScrolled = false
    private var currentMaxDragDeltaMs: Double = 0
    private var currentDragSamples = 0

    func measureCommit(
        source: String,
        target: ArtistWorkType,
        dataPreloaded: Bool,
        scrolledBeforeSwipe: Bool,
        triggerTimestamp: CFTimeInterval,
        commitCompletedTimestamp: CFTimeInterval,
        maxDragFrameDeltaMs: Double,
        dragSampleCount: Int,
        onComplete: @escaping (ArtistSwipePerfSample) -> Void
    ) {
        invalidate()
        endTimestamp = triggerTimestamp
        commitDurationMs = max(0, (commitCompletedTimestamp - triggerTimestamp) * 1000)
        firstFrameMs = 0
        frameCount = 0
        currentSource = source
        currentTarget = target
        currentPreloaded = dataPreloaded
        currentScrolled = scrolledBeforeSwipe
        currentMaxDragDeltaMs = maxDragFrameDeltaMs
        currentDragSamples = dragSampleCount
        completion = onComplete

        let link = CADisplayLink(target: self, selector: #selector(handleFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func invalidate() {
        displayLink?.invalidate()
        displayLink = nil
        completion = nil
    }

    @objc private func handleFrame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        frameCount += 1
        if frameCount == 1 {
            firstFrameMs = max(0, (now - endTimestamp) * 1000)
            return
        }
        let settledMs = max(firstFrameMs, (now - endTimestamp) * 1000)
        let sample = ArtistSwipePerfSample(
            source: currentSource,
            targetType: currentTarget,
            dataPreloaded: currentPreloaded,
            scrolledBeforeSwipe: currentScrolled,
            stateCommitMs: commitDurationMs,
            firstFrameMs: firstFrameMs,
            settledFrameMs: settledMs,
            maxDragFrameDeltaMs: currentMaxDragDeltaMs,
            dragSampleCount: currentDragSamples
        )
        Self.logger.notice("\(sample.summaryText, privacy: .public)")
        let callback = completion
        invalidate()
        callback?(sample)
    }
}

// MARK: - Native Directional Horizontal Pan Gesture

private struct HorizontalSwipePanGesture: UIGestureRecognizerRepresentable {
    let currentType: ArtistWorkType
    let isEnabled: Bool
    let onBegan: () -> Void
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat, CGFloat) -> Void
    let onCancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(currentType: currentType)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.currentType = currentType
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translationX = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began:
            onBegan()
            onChanged(translationX)
        case .changed:
            onChanged(translationX)
        case .ended:
            let velocityX = recognizer.velocity(in: recognizer.view).x
            onEnded(translationX, velocityX)
        case .cancelled, .failed:
            onCancelled()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var currentType: ArtistWorkType

        init(currentType: ArtistWorkType) {
            self.currentType = currentType
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return false
            }
            let velocity = pan.velocity(in: view)
            let location = pan.location(in: view)
            return ArtistSwipeEngine.shouldLockHorizontal(
                velocity: velocity,
                startX: location.x,
                current: currentType
            )
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Only yield to true screen-edge pop when touching the physical left edge.
            guard let view = gestureRecognizer.view else { return false }
            let startX = gestureRecognizer.location(in: view).x
            return startX < ArtistSwipeEngine.edgeBackMargin
                && otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Take priority over ancestor ScrollView vertical pans and iOS 26 full-screen
            // interactiveContentPopGestureRecognizer when swiping between tabs away from the left edge.
            guard otherGestureRecognizer is UIPanGestureRecognizer,
                  let view = gestureRecognizer.view else {
                return false
            }
            let startX = gestureRecognizer.location(in: view).x
            if startX < ArtistSwipeEngine.edgeBackMargin
                && otherGestureRecognizer is UIScreenEdgePanGestureRecognizer {
                return false
            }
            return true
        }
    }
}

/// Keeps both `illust` (index 0) and `manga` (index 1) panes permanently mounted
/// side-by-side so switching tabs never tears down or rebuilds `ArtworkGrid`,
/// while sizing the scroll container strictly to the active tab's height.
private struct ArtistSwipePagerLayout: Layout {
    let activeIndex: Int
    let inactiveVerticalOffset: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let width = proposal.width ?? 390
        let childProposal = ProposedViewSize(width: width, height: nil)
        guard subviews.indices.contains(activeIndex) else {
            return CGSize(width: width, height: 280)
        }
        let activeSize = subviews[activeIndex].sizeThatFits(childProposal)
        return CGSize(width: width, height: max(280, activeSize.height))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let width = bounds.width
        let childProposal = ProposedViewSize(width: width, height: nil)
        for (index, subview) in subviews.enumerated() {
            let pageDelta = CGFloat(index - activeIndex)
            let x = bounds.minX + pageDelta * width
            let y = bounds.minY + (index == activeIndex ? 0 : inactiveVerticalOffset)
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: childProposal
            )
        }
    }
}

private struct ArtistScrollThresholds: Equatable {
    let showCompactNavTitle: Bool
    let isWorksBarPinned: Bool
    let hasScrolledDown: Bool

    static let initial = ArtistScrollThresholds(
        showCompactNavTitle: false,
        isWorksBarPinned: false,
        hasScrolledDown: false
    )
}

// MARK: - Artist Profile View (Option A: Apple Music Hero + Detached Swipeable Works)

struct ArtistProfileView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pixivImageLoader) private var imageLoader
    @Environment(Library.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(LocalRecordsStore.self) private var records

    @AppStorage("grid.columns") private var columns = ArtworkGrid.defaultColumns
    @AppStorage("grid.regular.columns") private var regularColumnsOverride = 0

    let route: ArtistRoute

    @State private var profile: ArtistProfile?
    @State private var selectedType: ArtistWorkType = .illust
    @State private var worksByType: [ArtistWorkType: [Artwork]] = [:]
    @State private var worksVersionByType: [ArtistWorkType: Int] = [.illust: 0, .manga: 0]
    @State private var nextURLByType: [ArtistWorkType: URL] = [:]
    @State private var loadingTypes: Set<ArtistWorkType> = []
    @State private var pagingTypes: Set<ArtistWorkType> = []
    @State private var worksErrorByType: [ArtistWorkType: String] = [:]
    @State private var isLoadingProfile = false
    @State private var profileError: String?

    @State private var showInfoSheet = false
    @State private var pendingConnectionRoute: UserConnectionRoute?
    @State private var paneWidth: CGFloat = 0
    @State private var scrollThresholds: ArtistScrollThresholds = .initial
    @State private var lastPerfSample: ArtistSwipePerfSample?
    @State private var perfProbe = ArtistSwipeFrameProbe()

    private static let isUITesting = ProcessInfo.processInfo.arguments.contains("-UITesting")
    private static let worksAnchorID = "artistWorksTopAnchor"

    private var heroHeight: CGFloat {
        horizontalSizeClass == .regular ? 440 : 416
    }

    private var horizontalInset: CGFloat {
        horizontalSizeClass == .regular ? 24 : 16
    }

    private var displayName: String {
        profile?.name ?? route.name
    }

    private var resolvedUserID: Int? {
        profile?.id ?? route.id
    }

    private var isFollowing: Bool {
        library.isFollowing(userID: resolvedUserID, artistName: displayName)
    }

    private var currentFollowVisibility: PixivVisibility {
        library.followVisibility(userID: resolvedUserID, artistName: displayName)
    }

    private var heroMedia: ArtworkMedia? {
        profile?.background
            ?? worksByType[.illust]?.first?.media
            ?? profile?.avatar
            ?? route.avatar
    }

    private var usesBlurredHeroBackdrop: Bool {
        profile?.background == nil && worksByType[.illust]?.first == nil
    }

    private var showCompactNavTitle: Bool {
        scrollThresholds.showCompactNavTitle
    }

    private var isWorksBarPinned: Bool {
        scrollThresholds.isWorksBarPinned
    }

    private var artistWebURL: URL? {
        guard let id = resolvedUserID else { return nil }
        return URL(string: "https://www.pixiv.net/users/\(id)")
    }

    private var illustCount: Int {
        profile?.totalIllusts ?? worksByType[.illust]?.count ?? 0
    }

    private var mangaCount: Int {
        profile?.totalManga ?? worksByType[.manga]?.count ?? 0
    }

    private var heroSubtitleText: String? {
        var parts: [String] = []
        if let account = profile?.account, !account.isEmpty {
            parts.append("@\(account)")
        }
        if let region = profile?.region, !region.isEmpty {
            parts.append(region)
        } else if let followCount = profile?.totalFollowUsers, followCount > 0 {
            parts.append("\(followCount) 关注")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        artistHeroHeader

                        Color.clear
                            .frame(height: 1)
                            .id(Self.worksAnchorID)

                        detachedWorksControlBar(scrollProxy: scrollProxy, pinned: false)
                            .opacity(isWorksBarPinned ? 0 : 1)
                            .allowsHitTesting(!isWorksBarPinned)
                            .accessibilityHidden(isWorksBarPinned)

                        ArtistWorksSwipeSurface(
                            selectedType: selectedType,
                            containerWidth: max(paneWidth, 320),
                            reduceMotion: reduceMotion,
                            illustPane: EquatableView(content: makeWorksPane(for: .illust)),
                            mangaPane: EquatableView(content: makeWorksPane(for: .manga)),
                            onCommitSwipe: { target, triggerTimestamp, maxDragDeltaMs, dragSamples in
                                switchWorkType(
                                    to: target,
                                    source: "swipe",
                                    triggerTimestamp: triggerTimestamp,
                                    maxDragDeltaMs: maxDragDeltaMs,
                                    dragSamples: dragSamples,
                                    scrollProxy: scrollProxy
                                )
                            }
                        )
                        .padding(.top, 10)
                        .padding(.bottom, 28)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                        let quantized = floor(newWidth)
                        if quantized > 1, abs(quantized - paneWidth) >= 1 {
                            paneWidth = quantized
                        }
                    }
                }
                .onScrollGeometryChange(for: ArtistScrollThresholds.self) { geometry in
                    let offset = geometry.contentOffset.y + geometry.contentInsets.top
                    return ArtistScrollThresholds(
                        showCompactNavTitle: offset > heroHeight - 130,
                        isWorksBarPinned: offset > heroHeight - 98,
                        hasScrolledDown: offset > 40
                    )
                } action: { _, newThresholds in
                    if newThresholds != scrollThresholds {
                        scrollThresholds = newThresholds
                    }
                }
                .background(.canvas)
                .ignoresSafeArea(edges: .top)
                .scrollEdgeEffectStyle(.soft, for: .top)

                if isWorksBarPinned {
                    detachedWorksControlBar(scrollProxy: scrollProxy, pinned: true)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isWorksBarPinned)
        }
        .background(.canvas)
        .navigationTitle(showCompactNavTitle ? displayName : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let artistWebURL {
                    ShareLink(item: artistWebURL) {
                        Label("分享画师", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("artistShareButton")
                }

                Menu {
                    Button {
                        Task {
                            await library.setFollow(
                                userID: resolvedUserID,
                                artistName: displayName,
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
                                userID: resolvedUserID,
                                artistName: displayName,
                                followed: true,
                                visibility: .private
                            )
                        }
                    } label: {
                        Label("非公开关注（私密）", systemImage: "lock")
                    }

                    if isFollowing {
                        Button(role: .destructive) {
                            Task {
                                await library.setFollow(
                                    userID: resolvedUserID,
                                    artistName: displayName,
                                    followed: false,
                                    visibility: .public
                                )
                            }
                        } label: {
                            Label("取消关注", systemImage: "person.badge.minus")
                        }
                    }

                    Divider()

                    Button {
                        showInfoSheet = true
                    } label: {
                        Label("画师资料与简介", systemImage: "info.circle")
                    }

                    if let resolvedUserID {
                        Button {
                            UIPasteboard.general.string = String(resolvedUserID)
                            records.showToast("已复制画师 ID：\(resolvedUserID)")
                        } label: {
                            Label("复制画师 ID", systemImage: "doc.on.doc")
                        }
                    }

                    Button(role: .destructive) {
                        settings.blockArtist(id: resolvedUserID, name: displayName)
                        records.showToast("已屏蔽画师「\(displayName)」")
                    } label: {
                        Label("屏蔽此画师", systemImage: "person.slash")
                    }
                } label: {
                    Label("更多操作", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("artistFollowMenu")
            }
        }
        .overlay(alignment: .bottomLeading) {
            if Self.isUITesting {
                Text(lastPerfSample?.summaryText ?? "idle")
                    .font(.system(size: 4))
                    .foregroundStyle(.clear)
                    .frame(width: 24, height: 16)
                    .padding(.bottom, 40)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(lastPerfSample?.summaryText ?? "idle")
                    .accessibilityValue(selectedType.rawValue)
                    .accessibilityIdentifier("artistSwipePerfSummary")
            }
        }
        .sheet(isPresented: $showInfoSheet) {
            ArtistInfoSheet(
                displayName: displayName,
                account: profile?.account,
                artistID: resolvedUserID,
                avatar: profile?.avatar ?? route.avatar,
                profile: profile,
                illustCount: illustCount,
                mangaCount: mangaCount,
                onCopyID: { id in
                    UIPasteboard.general.string = String(id)
                    records.showToast("已复制画师 ID：\(id)")
                },
                onOpenConnections: { kind in
                    showInfoSheet = false
                    pendingConnectionRoute = UserConnectionRoute(
                        userID: resolvedUserID,
                        artistName: displayName,
                        initialKind: kind
                    )
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .navigationDestination(item: $pendingConnectionRoute) { connectionRoute in
            UserConnectionsView(route: connectionRoute)
        }
        .refreshable {
            await loadAll(force: true)
        }
        .task(id: "\(library.isLiveMode)-\(route.id ?? -1)-\(route.name)") {
            await loadAll(force: false)
        }
        .onDisappear {
            perfProbe.invalidate()
        }
    }

    // MARK: - Immersive Apple Music–Style Hero (Zero Enclosing Card)

    private var artistHeroHeader: some View {
        ZStack(alignment: .bottom) {
            heroBackdrop
                .frame(height: heroHeight)
                .frame(maxWidth: .infinity)
                .clipped()

            // Top contrast protection for status bar & floating Liquid Glass nav chrome.
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        Color.black.opacity(colorScheme == .dark ? 0.42 : 0.24),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 120)

                Spacer(minLength: 0)

                // Progressive bottom dissolve directly into open canvas (no card border).
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.canvas.opacity(0.42), location: 0.34),
                        .init(color: Color.canvas.opacity(0.88), location: 0.68),
                        .init(color: Color.canvas, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: heroHeight * 0.68)
            }
            .allowsHitTesting(false)

            // Centered Artist Identity + Apple Music 3-Control Action Cluster
            VStack(spacing: 0) {
                avatarView
                    .padding(.bottom, 12)

                Text(displayName)
                    .font(.system(size: horizontalSizeClass == .regular ? 34 : 30, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("artistProfileName")

                if let subtitle = heroSubtitleText {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.top, 5)
                        .padding(.horizontal, 24)
                        .accessibilityIdentifier("artistProfileSubtitle")
                }

                heroActionTriad
                    .padding(.top, 18)
            }
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var heroBackdrop: some View {
        if let media = heroMedia {
            CroppedImage(media: media, maxPixelSize: 1080)
                .scaleEffect(usesBlurredHeroBackdrop ? 1.15 : 1.0)
                .blur(radius: usesBlurredHeroBackdrop ? 22 : 0)
        } else {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.11, green: 0.16, blue: 0.28), Color.canvas]
                    : [Color(red: 0.78, green: 0.85, blue: 0.94), Color.canvas],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var avatarView: some View {
        Group {
            if let avatar = profile?.avatar ?? route.avatar {
                CroppedImage(media: avatar, maxPixelSize: 224)
            } else {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Text(String(displayName.prefix(1)))
                            .font(.title2.bold())
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: 66, height: 66)
        .clipShape(.circle)
        .overlay {
            Circle().strokeBorder(.white.opacity(colorScheme == .dark ? 0.28 : 0.75), lineWidth: 2)
        }
        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
    }

    private var heroActionTriad: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    showInfoSheet = true
                } label: {
                    Image(systemName: "info")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .shizukuGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("画师资料与简介")
                .accessibilityIdentifier("artistInfoButton")

                Button {
                    Task {
                        await library.setFollow(
                            userID: resolvedUserID,
                            artistName: displayName,
                            followed: !isFollowing,
                            visibility: .public
                        )
                    }
                } label: {
                    Label(
                        isFollowing
                            ? (currentFollowVisibility == .private ? "私密关注" : "已关注")
                            : "关注",
                        systemImage: isFollowing
                            ? (currentFollowVisibility == .private ? "lock.fill" : "checkmark")
                            : "plus"
                    )
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 138, minHeight: 46)
                    .padding(.horizontal, 18)
                    .foregroundStyle(colorScheme == .dark ? Color(red: 0.08, green: 0.08, blue: 0.10) : .white)
                    .shizukuGlassCapsule(interactive: true, prominent: true)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("公开关注", systemImage: "globe") {
                        Task {
                            await library.setFollow(
                                userID: resolvedUserID,
                                artistName: displayName,
                                followed: true,
                                visibility: .public
                            )
                        }
                    }
                    Button("非公开关注（私密）", systemImage: "lock") {
                        Task {
                            await library.setFollow(
                                userID: resolvedUserID,
                                artistName: displayName,
                                followed: true,
                                visibility: .private
                            )
                        }
                    }
                    if isFollowing {
                        Divider()
                        Button("取消关注", systemImage: "person.badge.minus", role: .destructive) {
                            Task {
                                await library.setFollow(
                                    userID: resolvedUserID,
                                    artistName: displayName,
                                    followed: false,
                                    visibility: .public
                                )
                            }
                        }
                    }
                }
                .accessibilityIdentifier("artistFollowButton")

                NavigationLink(
                    value: UserConnectionRoute(
                        userID: resolvedUserID,
                        artistName: displayName,
                        initialKind: .following
                    )
                ) {
                    Image(systemName: "person.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                        .shizukuGlassCircle(interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关注与粉丝")
                .accessibilityIdentifier("artistFollowingLink")
            }
        }
    }

    // MARK: - Detached Floating Works Switcher Bar

    private func detachedWorksControlBar(scrollProxy: ScrollViewProxy, pinned: Bool) -> some View {
        VStack(spacing: 0) {
            if !pinned {
                Divider()
                    .opacity(0.32)
                    .padding(.horizontal, horizontalInset)
                    .padding(.bottom, 10)
            }

            HStack(spacing: 10) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(ArtistWorkType.allCases) { type in
                            ShizukuGlassPill(
                                title: detachedTabTitle(for: type),
                                isSelected: selectedType == type
                            ) {
                                switchWorkType(
                                    to: type,
                                    source: "tap",
                                    triggerTimestamp: CACurrentMediaTime(),
                                    maxDragDeltaMs: 0,
                                    dragSamples: 0,
                                    scrollProxy: scrollProxy
                                )
                            }
                            .accessibilityIdentifier("artistWorkTab-\(type.rawValue)")
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("artistWorkTypePicker")

                Spacer(minLength: 8)

                columnDensityControl
            }
            .padding(.horizontal, horizontalInset)
            .padding(.vertical, 8)
        }
        .background {
            if pinned {
                Rectangle()
                    .fill(.bar)
                    .overlay(alignment: .bottom) {
                        Divider().opacity(0.28)
                    }
            } else {
                Color.canvas
            }
        }
    }

    @ViewBuilder
    private var columnDensityControl: some View {
        if horizontalSizeClass == .regular {
            Menu {
                Picker("列数密度", selection: $regularColumnsOverride) {
                    Text("自动适应宽度").tag(0)
                    Text("3 列").tag(3)
                    Text("4 列").tag(4)
                    Text("5 列").tag(5)
                }
            } label: {
                Label(
                    regularColumnsOverride == 0 ? "自动列数" : "\(regularColumnsOverride) 列",
                    systemImage: "square.grid.3x2"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .tint(.primary)
            .buttonStyle(.glass)
            .accessibilityIdentifier("artistColumnDensityMenu")
        } else {
            Button(
                "切换列数",
                systemImage: columns == 3 ? "square.grid.3x3" : "square.grid.2x2"
            ) {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    columns = columns == 3 ? 2 : 3
                }
            }
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 40, height: 40)
            .contentShape(.circle)
            .accessibilityValue(columns == 3 ? "3 列" : "2 列")
            .accessibilityIdentifier("artistColumnToggleButton")
        }
    }

    private func detachedTabTitle(for type: ArtistWorkType) -> String {
        switch type {
        case .illust: "插画 \(illustCount)"
        case .manga: "漫画 \(mangaCount)"
        }
    }

    // MARK: - Tab Switching & Data Prefetching

    private func makeWorksPane(for type: ArtistWorkType) -> ArtistWorksPane {
        ArtistWorksPane(
            workType: type,
            works: worksByType[type] ?? [],
            worksVersion: worksVersionByType[type] ?? 0,
            columns: columns,
            regularOverride: regularColumnsOverride,
            filterKey: settings.visibilityFilterKey,
            isLoading: loadingTypes.contains(type),
            isPaging: pagingTypes.contains(type),
            worksError: worksErrorByType[type],
            profileError: profile == nil ? profileError : nil,
            onRetryWorks: {
                Task { await loadWorks(for: type, force: true) }
            },
            onRetryProfile: {
                Task { await loadAll(force: true) }
            },
            onLoadMore: {
                Task { await loadMoreWorks(for: type) }
            }
        )
    }

    private func switchWorkType(
        to target: ArtistWorkType,
        source: String,
        triggerTimestamp: CFTimeInterval,
        maxDragDeltaMs: Double,
        dragSamples: Int,
        scrollProxy: ScrollViewProxy
    ) {
        guard target != selectedType else { return }

        let wasPreloaded = worksByType[target] != nil
        let wasScrolled = scrollThresholds.hasScrolledDown

        selectedType = target

        // Defer anchor alignment until after the first painted frame when pinned so frame 1
        // never stalls on a synchronous UIScrollView content-offset + LazyVStack relayout.
        let shouldAlignAnchor = isWorksBarPinned
        let commitCompletedTimestamp = CACurrentMediaTime()
        perfProbe.measureCommit(
            source: source,
            target: target,
            dataPreloaded: wasPreloaded,
            scrolledBeforeSwipe: wasScrolled,
            triggerTimestamp: triggerTimestamp,
            commitCompletedTimestamp: commitCompletedTimestamp,
            maxDragFrameDeltaMs: maxDragDeltaMs,
            dragSampleCount: dragSamples
        ) { sample in
            lastPerfSample = sample
            if shouldAlignAnchor {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
                    scrollProxy.scrollTo(Self.worksAnchorID, anchor: .top)
                }
            }
        }

        if !wasPreloaded {
            Task { await loadWorks(for: target, force: false) }
        }
    }

    @MainActor
    private func loadAll(force: Bool) async {
        async let profileTask: Void = loadProfile(force: force)
        async let illustTask: Void = loadWorks(for: .illust, force: force)
        async let mangaTask: Void = loadWorks(for: .manga, force: force)
        _ = await (profileTask, illustTask, mangaTask)
    }

    @MainActor
    private func loadProfile(force: Bool) async {
        if !force, profile != nil { return }
        guard !isLoadingProfile else { return }
        isLoadingProfile = true
        profileError = nil
        defer { isLoadingProfile = false }

        do {
            profile = try await library.loadArtistProfile(route: route)
        } catch is CancellationError {
            return
        } catch {
            profileError = error.localizedDescription
        }
    }

    @MainActor
    private func loadWorks(for type: ArtistWorkType, force: Bool) async {
        if !force, worksByType[type] != nil { return }
        guard !loadingTypes.contains(type) else { return }
        loadingTypes.insert(type)
        worksErrorByType[type] = nil
        defer { loadingTypes.remove(type) }

        do {
            let page = try await library.loadArtistWorks(route: route, type: type)
            worksByType[type] = page.works
            worksVersionByType[type, default: 0] += 1
            nextURLByType[type] = page.nextURL
            prewarmThumbnails(for: page.works)
        } catch is CancellationError {
            return
        } catch {
            worksErrorByType[type] = error.localizedDescription
        }
    }

    @MainActor
    private func loadMoreWorks(for type: ArtistWorkType) async {
        guard let nextURL = nextURLByType[type],
              !pagingTypes.contains(type),
              !loadingTypes.contains(type) else { return }
        pagingTypes.insert(type)
        defer { pagingTypes.remove(type) }

        do {
            let page = try await library.loadNextFeedPage(url: nextURL)
            var existing = worksByType[type] ?? []
            var seen = Set(existing.map(\.id))
            existing.append(contentsOf: page.works.filter { seen.insert($0.id).inserted })
            worksByType[type] = existing
            worksVersionByType[type, default: 0] += 1
            nextURLByType[type] = page.nextURL
            prewarmThumbnails(for: page.works)
        } catch {
            return
        }
    }

    private func prewarmThumbnails(for works: [Artwork]) {
        let previewURLs: [URL] = works.prefix(6).compactMap { work in
            if case let .remote(preview, _) = work.media {
                return preview
            }
            return nil
        }
        guard !previewURLs.isEmpty else { return }
        let loader = imageLoader
        Task(priority: .utility) {
            for url in previewURLs {
                if Task.isCancelled { break }
                if loader.cachedImageSync(for: url, maxPixelSize: 720) != nil { continue }
                _ = try? await loader.image(for: url, maxPixelSize: 720)
            }
        }
    }
}

// MARK: - Isolated Persistent Dual-Pane Swipe Deck (Zero Rebuild During Drag & Switch)

private struct ArtistWorksSwipeSurface<IllustPane: View, MangaPane: View>: View {
    let selectedType: ArtistWorkType
    let containerWidth: CGFloat
    let reduceMotion: Bool
    let illustPane: IllustPane
    let mangaPane: MangaPane
    let onCommitSwipe: (ArtistWorkType, CFTimeInterval, Double, Int) -> Void

    @State private var dragOffsetX: CGFloat = 0
    @State private var snapOffsetX: CGFloat = 0
    @State private var lastDragSampleTime: CFTimeInterval = 0
    @State private var maxDragFrameDeltaMs: Double = 0
    @State private var dragSampleCount = 0

    private var activeIndex: Int {
        selectedType == .illust ? 0 : 1
    }

    var body: some View {
        ArtistSwipePagerLayout(activeIndex: activeIndex, inactiveVerticalOffset: 0) {
            illustPane
                .allowsHitTesting(selectedType == .illust)
                .accessibilityHidden(selectedType != .illust)
            mangaPane
                .allowsHitTesting(selectedType == .manga)
                .accessibilityHidden(selectedType != .manga)
        }
        .offset(x: dragOffsetX + snapOffsetX)
        .frame(maxWidth: .infinity, minHeight: 280, alignment: .top)
        .clipped()
        .contentShape(.rect)
        .gesture(
            HorizontalSwipePanGesture(
                currentType: selectedType,
                isEnabled: true,
                onBegan: {
                    snapOffsetX = 0
                    lastDragSampleTime = CACurrentMediaTime()
                    maxDragFrameDeltaMs = 0
                    dragSampleCount = 0
                },
                onChanged: { rawX in
                    let now = CACurrentMediaTime()
                    if lastDragSampleTime > 0 {
                        let deltaMs = (now - lastDragSampleTime) * 1000
                        if deltaMs > maxDragFrameDeltaMs {
                            maxDragFrameDeltaMs = deltaMs
                        }
                        dragSampleCount += 1
                    }
                    lastDragSampleTime = now
                    dragOffsetX = ArtistSwipeEngine.dampedTranslation(
                        rawX,
                        current: selectedType,
                        containerWidth: containerWidth
                    )
                },
                onEnded: { rawX, velocityX in
                    let triggerTimestamp = CACurrentMediaTime()
                    let target = ArtistSwipeEngine.resolvedTarget(
                        current: selectedType,
                        translationX: rawX,
                        velocityX: velocityX,
                        containerWidth: containerWidth
                    )
                    let peakDelta = maxDragFrameDeltaMs
                    let sampleCount = dragSampleCount
                    let currentDrag = dragOffsetX
                    lastDragSampleTime = 0

                    if target != selectedType {
                        // Seamlessly preserve visual continuity from the finger release position
                        // to the settled page using a pure GPU offset animation (zero grid rebuild).
                        let remainingDelta = target == .manga
                            ? containerWidth + currentDrag
                            : -(containerWidth - currentDrag)
                        dragOffsetX = 0
                        if reduceMotion {
                            snapOffsetX = 0
                        } else {
                            snapOffsetX = max(-containerWidth, min(containerWidth, remainingDelta))
                        }
                        onCommitSwipe(target, triggerTimestamp, peakDelta, sampleCount)
                        if !reduceMotion {
                            withAnimation(.snappy(duration: 0.22)) {
                                snapOffsetX = 0
                            }
                        }
                    } else {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                            dragOffsetX = 0
                        }
                    }
                },
                onCancelled: {
                    lastDragSampleTime = 0
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        dragOffsetX = 0
                    }
                }
            )
        )
        .accessibilityIdentifier("artistWorksSwipeSurface")
    }
}

// MARK: - Equatable Works Pane (O(1) Equality — Skips Redundant Waterfall Layout)

private struct ArtistWorksPane: View, Equatable {
    let workType: ArtistWorkType
    let works: [Artwork]
    let worksVersion: Int
    let columns: Int
    let regularOverride: Int
    let filterKey: String
    let isLoading: Bool
    let isPaging: Bool
    let worksError: String?
    let profileError: String?
    let onRetryWorks: () -> Void
    let onRetryProfile: () -> Void
    let onLoadMore: () -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.workType == rhs.workType
            && lhs.worksVersion == rhs.worksVersion
            && lhs.works.count == rhs.works.count
            && lhs.columns == rhs.columns
            && lhs.regularOverride == rhs.regularOverride
            && lhs.filterKey == rhs.filterKey
            && lhs.isLoading == rhs.isLoading
            && lhs.isPaging == rhs.isPaging
            && lhs.worksError == rhs.worksError
            && lhs.profileError == rhs.profileError
    }

    var body: some View {
        if isLoading && works.isEmpty {
            ProgressView("正在加载画师作品…")
                .padding(.vertical, 52)
        } else if let worksError, works.isEmpty {
            ContentUnavailableView {
                Label("加载作品失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(worksError)
            } actions: {
                Button("重试", action: onRetryWorks)
                    .buttonStyle(.glass)
            }
            .padding(.vertical, 36)
        } else if let profileError, works.isEmpty {
            ContentUnavailableView {
                Label("加载画师资料失败", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text(profileError)
            } actions: {
                Button("重试", action: onRetryProfile)
                    .buttonStyle(.glass)
            }
            .padding(.vertical, 36)
        } else if works.isEmpty {
            ContentUnavailableView(
                workType == .illust ? "暂无插画作品" : "暂无漫画作品",
                systemImage: "photo.on.rectangle.angled"
            )
            .padding(.vertical, 44)
            .accessibilityIdentifier("artistWorksEmpty-\(workType.rawValue)")
        } else {
            ArtworkGrid(
                works: works,
                columns: columns,
                regularColumnOverride: regularOverride > 0 ? regularOverride : nil,
                isLoadingMore: isPaging,
                onLoadMore: onLoadMore
            )
        }
    }
}

// MARK: - Artist Info Sheet (Opened via Left `i` Liquid Glass Circle)

private struct ArtistInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    let displayName: String
    let account: String?
    let artistID: Int?
    let avatar: ArtworkMedia?
    let profile: ArtistProfile?
    let illustCount: Int
    let mangaCount: Int
    let onCopyID: (Int) -> Void
    let onOpenConnections: (UserConnectionKind) -> Void

    private struct InfoRowItem: Identifiable {
        let id: String
        let title: String
        let value: String
        let symbol: String
        let url: URL?
        let copyID: Int?
    }

    private var trimmedBio: String {
        profile?.bio.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var infoRows: [InfoRowItem] {
        var rows: [InfoRowItem] = []
        if let profile {
            if let region = profile.region, !region.isEmpty {
                rows.append(InfoRowItem(id: "region", title: "地区", value: region, symbol: "mappin.and.ellipse", url: nil, copyID: nil))
            }
            if let job = profile.job, !job.isEmpty {
                rows.append(InfoRowItem(id: "job", title: "职业", value: job, symbol: "briefcase", url: nil, copyID: nil))
            }
            if let webpage = profile.webpage {
                rows.append(InfoRowItem(
                    id: "webpage",
                    title: "个人主页",
                    value: webpage.host() ?? webpage.absoluteString,
                    symbol: "globe",
                    url: webpage,
                    copyID: nil
                ))
            }
            if let twitter = profile.twitterAccount, !twitter.isEmpty {
                rows.append(InfoRowItem(
                    id: "twitter",
                    title: "X (Twitter)",
                    value: "@\(twitter)",
                    symbol: "at",
                    url: profile.twitterURL,
                    copyID: nil
                ))
            }
            if profile.totalPublicBookmarks > 0 {
                rows.append(InfoRowItem(
                    id: "bookmarks",
                    title: "公开收藏",
                    value: "\(profile.totalPublicBookmarks)",
                    symbol: "heart",
                    url: nil,
                    copyID: nil
                ))
            }
        }
        if let artistID {
            rows.append(InfoRowItem(
                id: "pixivID",
                title: "Pixiv ID",
                value: "\(artistID)",
                symbol: "number",
                url: nil,
                copyID: artistID
            ))
        }
        return rows
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                headerRow
                framelessStatsStrip

                VStack(alignment: .leading, spacing: 8) {
                    Text("个人简介")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if !trimmedBio.isEmpty {
                        Text(trimmedBio)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("artistInfoBioText")
                    } else {
                        Text("该画师暂未填写个人简介")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .accessibilityIdentifier("artistInfoBioText")
                    }
                }

                if !infoRows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("资料与链接")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)

                        VStack(spacing: 0) {
                            ForEach(Array(infoRows.enumerated()), id: \.element.id) { index, row in
                                infoRowView(row)
                                if index < infoRows.count - 1 {
                                    Divider()
                                        .padding(.leading, 42)
                                        .opacity(0.45)
                                }
                            }
                        }
                        .shizukuGlassPanel(cornerRadius: 18)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 28)
        }
        .accessibilityIdentifier("artistInfoSheet")
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Group {
                if let avatar {
                    CroppedImage(media: avatar, maxPixelSize: 160)
                } else {
                    Circle()
                        .fill(.quaternary)
                        .overlay {
                            Text(String(displayName.prefix(1)))
                                .font(.headline.bold())
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(.circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayName)
                    .font(.headline.bold())
                    .lineLimit(1)
                if let account, !account.isEmpty {
                    Text("@\(account)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(.circle)
                    .shizukuGlassCircle(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
            .accessibilityIdentifier("closeArtistInfoSheet")
        }
    }

    private var framelessStatsStrip: some View {
        HStack(spacing: 0) {
            statColumn(value: "\(illustCount)", title: "插画")
            verticalDivider
            statColumn(value: "\(mangaCount)", title: "漫画")
            verticalDivider

            Button {
                onOpenConnections(.following)
            } label: {
                statColumn(
                    value: "\(profile?.totalFollowUsers ?? 0)",
                    title: "关注",
                    interactive: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("artistSheetFollowingButton")

            verticalDivider

            Button {
                onOpenConnections(.followers)
            } label: {
                statColumn(
                    value: "查看",
                    title: "粉丝",
                    interactive: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("artistFollowersLink")
        }
        .padding(.vertical, 6)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(width: 0.7, height: 28)
    }

    private func statColumn(value: String, title: String, interactive: Bool = false) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                Text(value)
                    .font(.headline.bold())
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                if interactive {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    @ViewBuilder
    private func infoRowView(_ row: InfoRowItem) -> some View {
        if let url = row.url {
            Link(destination: url) {
                rowContent(row, trailingSymbol: "arrow.up.right")
            }
            .buttonStyle(.plain)
        } else if let copyID = row.copyID {
            Button {
                onCopyID(copyID)
            } label: {
                rowContent(row, trailingSymbol: "doc.on.doc")
            }
            .buttonStyle(.plain)
        } else {
            rowContent(row, trailingSymbol: nil)
        }
    }

    private func rowContent(_ row: InfoRowItem, trailingSymbol: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 20)

            Text(row.title)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer(minLength: 12)

            HStack(spacing: 4) {
                Text(row.value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(.rect)
    }
}
