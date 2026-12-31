import SwiftUI

struct ArtworkViewerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pixivImageLoader) private var loader
    @Environment(LocalRecordsStore.self) private var records

    let work: Artwork
    let initialPage: Int

    @State private var currentPage: Int
    @State private var showChrome = true
    @State private var isSaving = false
    @State private var statusBanner: String?
    @State private var saveError: String?

    init(work: Artwork, initialPage: Int = 0) {
        self.work = work
        self.initialPage = initialPage
        let clamped = min(max(initialPage, 0), max(work.allPages.count - 1, 0))
        _currentPage = State(initialValue: clamped)
    }

    private var pages: [ArtworkMedia] {
        work.allPages
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $currentPage) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, media in
                    ZoomableArtworkPage(
                        media: media,
                        onSingleTap: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showChrome.toggle()
                            }
                        },
                        onDismissGesture: { dismiss() }
                    )
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            if showChrome {
                VStack {
                    topBar
                    Spacer()
                    if pages.count > 1 {
                        thumbnailStrip
                    }
                }
                .transition(.opacity)
            }

            if let statusBanner {
                VStack {
                    Spacer()
                    Text(statusBanner)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.75), in: .capsule)
                        .padding(.bottom, pages.count > 1 ? 84 : 28)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .alert(
            "保存失败",
            isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )
        ) {
            Button("好", role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if pages.count > 1 {
                Text("\(currentPage + 1) / \(pages.count)")
                    .font(.subheadline.bold()).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect()
                    .accessibilityIdentifier("viewerPageIndicator")
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    Task { await saveCurrentPage() }
                } label: {
                    Group {
                        if isSaving {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
                .accessibilityLabel("保存当前原图")
                .accessibilityIdentifier("viewerSaveButton")

                ShareLink(item: work.pixivWebURL) {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("分享作品")

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭全屏")
                .accessibilityIdentifier("viewerCloseButton")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .glassEffect()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var thumbnailStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, media in
                        Button {
                            withAnimation(.snappy) {
                                currentPage = index
                            }
                        } label: {
                            CroppedImage(media: media)
                                .frame(width: 40, height: 52)
                                .clipShape(.rect(cornerRadius: 7))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(index == currentPage ? .white : .white.opacity(0.25), lineWidth: index == currentPage ? 2 : 0.8)
                                }
                        }
                        .buttonStyle(.plain)
                        .id(index)
                        .accessibilityLabel("第 \(index + 1) 页")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .background(.black.opacity(0.45), in: .capsule)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .onChange(of: currentPage) { _, next in
                withAnimation(.snappy) {
                    proxy.scrollTo(next, anchor: .center)
                }
            }
        }
    }

    @MainActor
    private func saveCurrentPage() async {
        guard pages.indices.contains(currentPage), !isSaving else { return }
        isSaving = true
        let taskID = records.beginDownload(for: work, totalCount: 1)
        defer { isSaving = false }
        do {
            try await PhotoSaveService.save(media: pages[currentPage], using: loader)
            records.markDownloadSucceeded(taskID: taskID, savedCount: 1)
            showToast("已保存原图到相册")
        } catch {
            records.markDownloadFailed(taskID: taskID, error: error.localizedDescription)
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func showToast(_ text: String) {
        withAnimation(.easeInOut) { statusBanner = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeInOut) {
                if statusBanner == text { statusBanner = nil }
            }
        }
    }
}

private struct ZoomableArtworkPage: View {
    let media: ArtworkMedia
    let onSingleTap: () -> Void
    let onDismissGesture: () -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var dismissDragY: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            FullArtworkImage(media: media)
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(scale)
                .offset(x: offset.width, y: offset.height + dismissDragY)
                .contentShape(.rect)
                .gesture(magnifyGesture)
                .simultaneousGesture(dragGesture(in: proxy.size))
                .onTapGesture(count: 2) {
                    withAnimation(.spring(duration: 0.25)) {
                        if scale > 1.05 {
                            resetZoom()
                        } else {
                            scale = 2.5
                            lastScale = 2.5
                        }
                    }
                }
                .onTapGesture(count: 1, perform: onSingleTap)
        }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let proposed = lastScale * value.magnification
                scale = min(max(proposed, 1), 4)
            }
            .onEnded { _ in
                if scale < 1.05 {
                    withAnimation(.spring(duration: 0.25)) { resetZoom() }
                } else {
                    lastScale = scale
                }
            }
    }

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                if scale > 1.05 {
                    let maxX = (size.width * (scale - 1)) / 2
                    let maxY = (size.height * (scale - 1)) / 2
                    let rawX = lastOffset.width + value.translation.width
                    let rawY = lastOffset.height + value.translation.height
                    offset = CGSize(
                        width: min(max(rawX, -maxX), maxX),
                        height: min(max(rawY, -maxY), maxY)
                    )
                } else if abs(value.translation.height) > abs(value.translation.width) && value.translation.height > 0 {
                    dismissDragY = value.translation.height
                }
            }
            .onEnded { value in
                if scale > 1.05 {
                    lastOffset = offset
                } else if dismissDragY > 110 || value.predictedEndTranslation.height > 200 {
                    onDismissGesture()
                } else {
                    withAnimation(.spring(duration: 0.25)) { dismissDragY = 0 }
                }
            }
    }

    private func resetZoom() {
        scale = 1
        lastScale = 1
        offset = .zero
        lastOffset = .zero
        dismissDragY = 0
    }
}
