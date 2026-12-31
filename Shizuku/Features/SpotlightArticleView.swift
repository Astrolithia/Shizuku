import SwiftUI
import WebKit

struct SpotlightArticleView: View {
    @Environment(Library.self) private var library
    @Environment(\.openURL) private var openURL

    let article: SpotlightArticle

    @State private var webPage: WebPage?
    @State private var loadError: String?
    @State private var linkedArtwork: Artwork?
    @State private var linkedArtist: ArtistRoute?
    @State private var lookupError: String?

    var body: some View {
        Group {
            if article.isOfflineSample && !library.isLiveMode {
                offlineArticleReader
            } else {
                liveArticleReader
            }
        }
        .navigationTitle(article.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: article.articleURL) {
                    Label("分享特辑", systemImage: "square.and.arrow.up")
                }
                Button("在浏览器打开", systemImage: "safari") {
                    openURL(article.articleURL)
                }
                .accessibilityIdentifier("spotlightOpenExternal")
            }
        }
        .navigationDestination(item: $linkedArtwork) { ArtworkDetail(work: $0) }
        .navigationDestination(item: $linkedArtist) { ArtistProfileView(route: $0) }
        .alert(
            "打开链接失败",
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

    private var offlineArticleReader: some View {
        let featuredWorks = article.sampleWorkIDs.compactMap { id in
            library.catalog.works.first(where: { $0.id == id })
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let thumbnail = article.thumbnail {
                    CroppedImage(media: thumbnail)
                        .frame(height: 220)
                        .clipShape(.rect(cornerRadius: 18))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(article.subcategoryLabel)
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .foregroundStyle(.canvas)
                            .background(.primary, in: .capsule)

                        if !article.publishDate.isEmpty {
                            Text(article.publishDate)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(article.title)
                        .font(.title2.bold())
                        .accessibilityIdentifier("spotlightArticleTitle")

                    if let summary = article.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if !featuredWorks.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("本期收录作品")
                            .font(.headline)

                        ForEach(featuredWorks) { work in
                            VStack(alignment: .leading, spacing: 10) {
                                NavigationLink(value: work) {
                                    CroppedImage(media: work.media)
                                        .frame(height: 210)
                                        .clipShape(.rect(cornerRadius: 14))
                                        .contentShape(.rect(cornerRadius: 14))
                                }
                                .buttonStyle(.plain)
                                .contentShape(.contextMenuPreview, .rect(cornerRadius: 14))
                                .artworkImageContextMenu(work: work)
                                .accessibilityIdentifier("spotlightWork-\(work.id)")

                                HStack {
                                    NavigationLink(value: work) {
                                        Text(work.title)
                                            .font(.headline)
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)

                                    Spacer()

                                    NavigationLink(value: ArtistRoute(work: work)) {
                                        HStack(spacing: 6) {
                                            Avatar(work: work, size: 22)
                                            Text(work.artist)
                                                .font(.caption.bold())
                                        }
                                        .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("spotlightArtist-\(work.id)")
                                }
                            }
                            .padding(12)
                            .background(.regularMaterial, in: .rect(cornerRadius: 18))
                            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.quaternary, lineWidth: 0.6) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(.canvas)
    }

    private var liveArticleReader: some View {
        ZStack {
            if let webPage {
                WebView(webPage)
                    .webViewBackForwardNavigationGestures(.enabled)

                if webPage.isLoading {
                    ProgressView(value: webPage.estimatedProgress)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            } else if loadError == nil {
                ProgressView("正在加载 Pixivision 特辑…")
            }

            if let loadError {
                ContentUnavailableView {
                    Label("特辑加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(loadError)
                } actions: {
                    Button("重试") { Task { await loadArticleWebPage() } }
                        .buttonStyle(.glass)
                }
                .background(.canvas)
            }
        }
        .task(id: article.articleURL) {
            if webPage == nil {
                await loadArticleWebPage()
            }
        }
    }

    @MainActor
    private func loadArticleWebPage() async {
        loadError = nil
        let decider = SpotlightNavigationDecider(
            onArtworkID: { id in
                Task { await openArtwork(id: id) }
            },
            onArtistID: { id in
                Task { @MainActor in
                    linkedArtist = ArtistRoute(id: id, name: "画师 #\(id)", avatar: nil)
                }
            },
            onExternalURL: { url in
                Task { @MainActor in
                    openURL(url)
                }
            }
        )
        let page = webPage ?? WebPage(navigationDecider: decider)
        webPage = page
        do {
            for try await _ in page.load(article.articleURL) {}
        } catch {
            guard !Task.isCancelled, (error as? URLError)?.code != .cancelled else { return }
            loadError = error.localizedDescription
        }
    }

    @MainActor
    private func openArtwork(id: Int) async {
        do {
            linkedArtwork = try await library.lookupArtwork(id: id)
        } catch is CancellationError {
            return
        } catch {
            lookupError = error.localizedDescription
        }
    }
}

private struct SpotlightNavigationDecider: WebPage.NavigationDeciding {
    let onArtworkID: @Sendable (Int) -> Void
    let onArtistID: @Sendable (Int) -> Void
    let onExternalURL: @Sendable (URL) -> Void

    func decidePolicy(
        for action: WebPage.NavigationAction,
        preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }

        if action.navigationType == .linkActivated {
            if let match = DirectIDParser.parse(url.absoluteString) {
                switch match {
                case let .artwork(id):
                    onArtworkID(id)
                    return .cancel
                case let .artist(id):
                    onArtistID(id)
                    return .cancel
                case .numeric:
                    break
                }
            }

            if let host = url.host()?.lowercased(), !host.contains("pixivision.net"),
               ["https", "http"].contains(url.scheme) {
                onExternalURL(url)
                return .cancel
            }
        }

        return ["https", "http"].contains(url.scheme) ? .allow : .cancel
    }
}
