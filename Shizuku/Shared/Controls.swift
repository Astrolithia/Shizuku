import SwiftUI
import UIKit

extension ShapeStyle where Self == Color {
    static var canvas: Color { Color(uiColor: .systemGroupedBackground) }
}

// MARK: - Native iOS 26 Liquid Glass Controls (Aligned with Shiori)

extension View {
    func shizukuGlassCapsule(
        tint: Color? = nil,
        interactive: Bool = false,
        prominent: Bool = false
    ) -> some View {
        modifier(ShizukuGlassCapsuleModifier(tint: tint, interactive: interactive, prominent: prominent))
    }

    func shizukuGlassCircle(
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(ShizukuGlassCircleModifier(tint: tint, interactive: interactive))
    }

    func shizukuGlassPanel(cornerRadius: CGFloat = 20) -> some View {
        modifier(ShizukuGlassPanelModifier(cornerRadius: cornerRadius))
    }
}

private struct ShizukuGlassCapsuleModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool
    let prominent: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var prominentFill: Color {
        if let tint { return tint }
        return colorScheme == .dark ? Color.white.opacity(0.92) : Color(red: 0.08, green: 0.08, blue: 0.10)
    }

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(
                    Capsule().fill(
                        prominent ? prominentFill : (tint ?? Color(uiColor: .secondarySystemGroupedBackground))
                    )
                )
                .overlay {
                    Capsule().strokeBorder(
                        .primary.opacity(colorSchemeContrast == .increased ? 0.30 : 0.12),
                        lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.6
                    )
                }
        } else {
            let glass: Glass = if prominent {
                interactive ? .regular.tint(prominentFill).interactive() : .regular.tint(prominentFill)
            } else if let tint {
                interactive ? .regular.tint(tint).interactive() : .regular.tint(tint)
            } else {
                interactive ? .regular.interactive() : .regular
            }
            content
                .glassEffect(glass, in: .capsule)
                .overlay {
                    if colorSchemeContrast == .increased {
                        Capsule().strokeBorder(
                            prominent ? Color.primary.opacity(0.35) : Color.primary.opacity(0.24),
                            lineWidth: 1
                        )
                    }
                }
        }
    }
}

private struct ShizukuGlassCircleModifier: ViewModifier {
    let tint: Color?
    let interactive: Bool

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Circle().fill(tint ?? Color(uiColor: .secondarySystemGroupedBackground)))
                .overlay {
                    Circle().strokeBorder(
                        .primary.opacity(colorSchemeContrast == .increased ? 0.30 : 0.12),
                        lineWidth: colorSchemeContrast == .increased ? 1.2 : 0.6
                    )
                }
        } else {
            let glass: Glass = if let tint {
                interactive ? .regular.tint(tint).interactive() : .regular.tint(tint)
            } else {
                interactive ? .regular.interactive() : .regular
            }
            content
                .glassEffect(glass, in: .circle)
        }
    }
}

private struct ShizukuGlassPanelModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content
                .background(shape.fill(Color(uiColor: .secondarySystemGroupedBackground)))
                .overlay {
                    shape.strokeBorder(.primary.opacity(colorSchemeContrast == .increased ? 0.28 : 0.10), lineWidth: 0.8)
                }
        } else {
            content
                .glassEffect(.regular, in: shape)
                .overlay {
                    shape.strokeBorder(.primary.opacity(colorSchemeContrast == .increased ? 0.26 : 0.08), lineWidth: 0.5)
                }
        }
    }
}

struct ShizukuGlassPill: View {
    let title: String
    var systemImage: String? = nil
    var isSelected: Bool
    var compact: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var foregroundColor: Color {
        if isSelected {
            return colorScheme == .dark ? Color(red: 0.08, green: 0.08, blue: 0.10) : .white
        }
        return .primary
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(compact ? .caption2.weight(.semibold) : .footnote.weight(.semibold))
                }
                Text(title)
                    .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 12 : 14)
            .frame(minHeight: compact ? 32 : 36)
            .foregroundStyle(foregroundColor)
            .shizukuGlassCapsule(interactive: true, prominent: isSelected)
            .frame(minHeight: compact ? 36 : 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct BookmarkButton: View {
    @Environment(Library.self) private var library
    let work: Artwork
    var onEdit: (() -> Void)?

    var body: some View {
        let saved = library.isBookmarked(work)
        Button(saved ? "取消收藏" : "收藏作品", systemImage: saved ? "heart.fill" : "heart") {
            library.toggleBookmark(work)
        }
        .labelStyle(.iconOnly)
        .font(.title3.bold())
        .foregroundStyle(saved ? Color.pink : Color.primary)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityIdentifier("bookmark")
        .contextMenu {
            if let onEdit {
                Button("编辑收藏标签与可见性", systemImage: "tag", action: onEdit)
            }
            Button(saved ? "取消收藏" : "快速公开收藏", systemImage: saved ? "heart.slash" : "heart") {
                library.toggleBookmark(work)
            }
        }
    }
}

struct Chips: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let labels: [String]
    let selected: String?
    let action: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(labels, id: \.self) { label in
                        ShizukuGlassPill(
                            title: label,
                            isSelected: label == selected
                        ) {
                            action(label)
                        }
                    }
                }
            }
            .padding(.horizontal, horizontalSizeClass == .regular ? 24 : 18)
        }
        .scrollIndicators(.hidden)
    }
}

struct CroppedImage: View {
    private struct FetchKey: Hashable {
        let url: URL
        let maxPixelSize: Int?
    }

    let media: ArtworkMedia
    var useFullResolution = false
    var maxPixelSize: Int? = nil

    @Environment(\.pixivImageLoader) private var loader
    @State private var loadedImage: CGImage?
    @State private var loadedKey: FetchKey?
    @State private var failedKey: FetchKey?

    var body: some View {
        GeometryReader { proxy in
            Group {
                switch media {
                case let .asset(name):
                    Image(decorative: name)
                        .resizable()
                        .scaledToFill()
                case let .remote(preview, full):
                    let targetURL = useFullResolution ? full : preview
                    let effectiveMaxPixels = useFullResolution ? nil : maxPixelSize
                    let key = FetchKey(url: targetURL, maxPixelSize: effectiveMaxPixels)
                    let displayedImage = (loadedKey == key ? loadedImage : nil)
                        ?? loader.cachedImageSync(for: targetURL, maxPixelSize: effectiveMaxPixels)
                    Group {
                        if let displayedImage {
                            Image(decorative: displayedImage, scale: 1)
                                .resizable()
                                .scaledToFill()
                        } else if failedKey == key {
                            Rectangle()
                                .fill(.quaternary)
                                .overlay {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                        } else {
                            Rectangle()
                                .fill(.quaternary.opacity(0.65))
                        }
                    }
                    .task(id: key) {
                        await fetch(key: key)
                    }
                    .onDisappear {
                        loadedImage = nil
                        loadedKey = nil
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .contentShape(.rect)
        }
        .contentShape(.rect)
    }

    @MainActor
    private func fetch(key: FetchKey) async {
        if let cached = loader.cachedImageSync(for: key.url, maxPixelSize: key.maxPixelSize) {
            loadedImage = cached
            loadedKey = key
            failedKey = nil
            return
        }
        if loadedKey == key, loadedImage != nil {
            failedKey = nil
            return
        }
        failedKey = nil
        loadedImage = nil
        loadedKey = nil
        do {
            let image = try await loader.image(for: key.url, maxPixelSize: key.maxPixelSize)
            guard !Task.isCancelled else { return }
            loadedImage = image
            loadedKey = key
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadedImage = nil
            loadedKey = nil
            failedKey = key
        }
    }
}

struct FullArtworkImage: View {
    let media: ArtworkMedia

    @Environment(\.pixivImageLoader) private var loader
    @Environment(AppSettings.self) private var settings
    @State private var previewImage: CGImage?
    @State private var fullImage: CGImage?
    @State private var loadedKey: String?
    @State private var failedKey: String?

    var body: some View {
        switch media {
        case let .asset(name):
            Image(decorative: name)
                .resizable()
                .scaledToFit()
        case let .remote(preview, full):
            let primaryTarget = settings.imageQuality == .dataSaver ? preview : full
            let requestKey = "\(full.absoluteString)-\(settings.imageQuality.rawValue)"
            let displayedImage = (loadedKey == requestKey ? (fullImage ?? previewImage) : nil)
                ?? loader.cachedImageSync(for: primaryTarget)
                ?? (settings.imageQuality == .balanced ? loader.cachedImageSync(for: preview) : nil)
            Group {
                if let image = displayedImage {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                } else if failedKey == requestKey {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.quaternary)
                        .aspectRatio(0.75, contentMode: .fit)
                        .overlay {
                            Label("图片加载失败", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                        }
                } else {
                    Rectangle()
                        .fill(.quaternary.opacity(0.5))
                        .aspectRatio(0.75, contentMode: .fit)
                        .overlay { ProgressView() }
                }
            }
            .task(id: requestKey) {
                await load(preview: preview, full: full, quality: settings.imageQuality, key: requestKey)
            }
        }
    }

    @MainActor
    private func load(preview: URL, full: URL, quality: ImageQualityPreset, key: String) async {
        failedKey = nil
        let primaryTarget = quality == .dataSaver ? preview : full
        if let cachedPrimary = loader.cachedImageSync(for: primaryTarget) {
            fullImage = cachedPrimary
            previewImage = cachedPrimary
            loadedKey = key
            return
        }
        fullImage = nil
        previewImage = nil
        loadedKey = key
        if quality == .balanced {
            if let cachedPreview = loader.cachedImageSync(for: preview) {
                previewImage = cachedPreview
            } else if preview != full {
                let loadedPreview = try? await loader.image(for: preview)
                guard !Task.isCancelled else { return }
                previewImage = loadedPreview
            }
        }
        do {
            let loadedPrimary = try await loader.image(for: primaryTarget)
            guard !Task.isCancelled else { return }
            fullImage = loadedPrimary
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if previewImage == nil {
                failedKey = key
            }
        }
    }
}

struct Avatar: View {
    let media: ArtworkMedia?
    let fallbackInitial: String
    var size: CGFloat = 28

    init(work: Artwork, size: CGFloat = 28) {
        self.media = work.avatar
        self.fallbackInitial = String(work.artist.prefix(1))
        self.size = size
    }

    init(url: URL?, fallbackInitial: String, size: CGFloat = 28) {
        self.media = url.map { .remote(preview: $0, full: $0) }
        self.fallbackInitial = fallbackInitial
        self.size = size
    }

    private var quantizedAvatarPixelSize: Int {
        if size <= 32 { return 96 }
        if size <= 64 { return 192 }
        return 256
    }

    var body: some View {
        Group {
            if let media {
                CroppedImage(media: media, maxPixelSize: quantizedAvatarPixelSize)
            } else {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Text(fallbackInitial)
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

struct GridHeading: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    @Binding var columns: Int
    @Binding var regularOverride: Int
    var onColumnsWillChange: (() -> Void)? = nil

    init(
        title: String,
        columns: Binding<Int>,
        regularOverride: Binding<Int> = .constant(0),
        onColumnsWillChange: (() -> Void)? = nil
    ) {
        self.title = title
        _columns = columns
        _regularOverride = regularOverride
        self.onColumnsWillChange = onColumnsWillChange
    }

    var body: some View {
        HStack {
            Text(title)
                .font(horizontalSizeClass == .regular ? .title2.bold() : .title3.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if horizontalSizeClass == .regular {
                Menu {
                    Picker("列数密度", selection: $regularOverride) {
                        Text("自动适应宽度").tag(0)
                        Text("3 列").tag(3)
                        Text("4 列").tag(4)
                        Text("5 列").tag(5)
                    }
                } label: {
                    Label(
                        regularOverride == 0 ? "自动列数" : "\(regularOverride) 列",
                        systemImage: "square.grid.3x2"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .tint(.primary)
                .buttonStyle(.glass)
                .accessibilityIdentifier("regularGridColumnsMenu")
            } else {
                Button("切换列数", systemImage: columns == 3 ? "square.grid.3x3" : "square.grid.2x2") {
                    onColumnsWillChange?()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        columns = columns == 3 ? 2 : 3
                    }
                }
                .labelStyle(.iconOnly).foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .accessibilityValue(columns == 3 ? "3 列" : "2 列")
                .accessibilityIdentifier("gridColumnToggleButton")
            }
        }
        .padding(.leading, horizontalSizeClass == .regular ? 24 : 18)
        .padding(.trailing, horizontalSizeClass == .regular ? 24 : 6)
    }
}

private struct ArtworkImageContextMenuModifier: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(LocalRecordsStore.self) private var records
    @Environment(\.pixivImageLoader) private var loader

    let work: Artwork
    let pageIndex: Int?
    let showBookmarkAction: Bool
    let onOpenFullscreen: (() -> Void)?

    func body(content: Content) -> some View {
        let pages = work.allPages
        let safeIndex = pageIndex.map { min(max($0, 0), max(pages.count - 1, 0)) }
        let targetMedia = safeIndex.map { pages[$0] } ?? work.media
        let saved = library.isBookmarked(work)

        content.contextMenu {
            if pages.count > 1 && !work.isUgoira {
                Button(
                    safeIndex.map { "保存第 \($0 + 1) 页原图" } ?? "保存封面原图到相册",
                    systemImage: "square.and.arrow.down"
                ) {
                    Task {
                        await records.saveImage(
                            work: work,
                            media: targetMedia,
                            pageIndex: safeIndex,
                            using: loader
                        )
                    }
                }

                Button(
                    "保存全部 \(pages.count) 张原图",
                    systemImage: "square.and.arrow.down.on.square"
                ) {
                    Task {
                        await records.saveAllImages(work: work, using: loader)
                    }
                }
            } else {
                Button("保存原图到相册", systemImage: "square.and.arrow.down") {
                    Task {
                        await records.saveImage(
                            work: work,
                            media: targetMedia,
                            pageIndex: safeIndex,
                            using: loader
                        )
                    }
                }
            }

            if let onOpenFullscreen {
                Divider()
                Button("全屏查看", systemImage: "arrow.up.left.and.arrow.down.right", action: onOpenFullscreen)
            }

            if showBookmarkAction {
                Divider()
                Button(
                    saved ? "取消收藏" : "收藏作品",
                    systemImage: saved ? "heart.slash" : "heart"
                ) {
                    library.toggleBookmark(work)
                    records.showToast(saved ? "已取消收藏" : "已收藏「\(work.title)」")
                }
            }

            Divider()

            Button("复制作品 ID", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = String(work.id)
                records.showToast("已复制作品 ID：\(work.id)")
            }

            ShareLink(item: work.pixivWebURL) {
                Label("分享作品链接", systemImage: "square.and.arrow.up")
            }
        }
    }
}

extension View {
    func artworkImageContextMenu(
        work: Artwork,
        pageIndex: Int? = nil,
        showBookmarkAction: Bool = true,
        onOpenFullscreen: (() -> Void)? = nil
    ) -> some View {
        modifier(
            ArtworkImageContextMenuModifier(
                work: work,
                pageIndex: pageIndex,
                showBookmarkAction: showBookmarkAction,
                onOpenFullscreen: onOpenFullscreen
            )
        )
    }
}
