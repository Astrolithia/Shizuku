import SwiftUI

struct MangaSeriesView: View {
    @Environment(Library.self) private var library

    let route: MangaSeriesRoute

    @State private var detail: MangaSeriesDetail?
    @State private var works: [Artwork] = []
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var isUpdatingWatchlist = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let detail {
                    headerCard(detail)
                }

                if isLoading && works.isEmpty {
                    ProgressView("正在加载漫画系列…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                } else if let errorMessage, works.isEmpty {
                    ContentUnavailableView {
                        Label("加载系列失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") { Task { await load(force: true) } }
                            .buttonStyle(.glass)
                    }
                    .padding(.vertical, 48)
                } else if works.isEmpty {
                    ContentUnavailableView("该系列暂无作品", systemImage: "books.vertical")
                        .padding(.vertical, 48)
                } else {
                    Text("系列目录（\(detail?.workCount ?? works.count) 话）")
                        .font(.title3.bold())
                        .padding(.horizontal, 18)

                    ArtworkGrid(
                        works: works,
                        columns: 2,
                        firstRank: 1,
                        isLoadingMore: isPaging,
                        onLoadMore: library.isLiveMode ? {
                            Task { await loadMore() }
                        } : nil
                    )
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(.canvas)
        .navigationTitle(detail?.title ?? route.title ?? "漫画系列")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable {
            await load(force: true)
        }
        .task(id: "\(route.id)-\(library.isLiveMode)") {
            await load(force: false)
        }
    }

    private func headerCard(_ detail: MangaSeriesDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let cover = detail.cover ?? works.first?.media {
                        CroppedImage(media: cover)
                    } else {
                        Rectangle()
                            .fill(.quaternary)
                            .overlay {
                                Image(systemName: "books.vertical")
                                    .foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(width: 84, height: 112)
                .clipShape(.rect(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.title)
                        .font(.title3.bold())
                        .accessibilityIdentifier("mangaSeriesTitle")

                    HStack(spacing: 8) {
                        Label("共 \(detail.workCount) 话", systemImage: "books.vertical")
                        if !detail.createDate.isEmpty {
                            Text("· \(detail.createDate)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let author = detail.author {
                        NavigationLink(value: author) {
                            HStack(spacing: 6) {
                                if let avatar = author.avatar {
                                    CroppedImage(media: avatar)
                                        .frame(width: 22, height: 22)
                                        .clipShape(.circle)
                                }
                                Text(author.name)
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await toggleWatchlist() }
                    } label: {
                        Label(
                            detail.watchlistAdded ? "已加入追更" : "加入追更",
                            systemImage: detail.watchlistAdded ? "bookmark.fill" : "bookmark"
                        )
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .foregroundStyle(detail.watchlistAdded ? Color.primary : Color.canvas)
                        .background {
                            if detail.watchlistAdded {
                                Capsule().fill(.thinMaterial).stroke(.quaternary)
                            } else {
                                Capsule().fill(.primary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isUpdatingWatchlist)
                    .padding(.top, 2)
                    .accessibilityIdentifier("mangaWatchlistToggleButton")
                }
            }

            if let caption = PixivHTMLParser.attributedCaption(from: detail.caption) {
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary, lineWidth: 0.6) }
        .padding(.horizontal, 16)
    }

    @MainActor
    private func load(force: Bool) async {
        if !force, detail != nil { return }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await library.loadMangaSeries(id: route.id)
            detail = page.detail
            works = page.works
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
            let page = try await library.loadMoreMangaSeries(url: nextURL)
            var seen = Set(works.map(\.id))
            works.append(contentsOf: page.works.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }

    @MainActor
    private func toggleWatchlist() async {
        guard var current = detail, !isUpdatingWatchlist else { return }
        let nextState = !current.watchlistAdded
        isUpdatingWatchlist = true
        current.watchlistAdded = nextState
        detail = current
        defer { isUpdatingWatchlist = false }

        do {
            try await library.setMangaWatchlist(seriesID: current.id, watching: nextState)
        } catch is CancellationError {
            return
        } catch {
            current.watchlistAdded = !nextState
            detail = current
            library.actionError = error.localizedDescription
        }
    }
}
