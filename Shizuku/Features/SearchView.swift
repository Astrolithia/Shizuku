import SwiftUI

struct SearchView: View {
    @Environment(Library.self) private var library
    @State private var query = ""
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

    var body: some View {
        ScrollView {
            if query.isEmpty {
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
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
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
                        }.padding(.horizontal, 18)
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
            } else {
                SearchGrid(term: query)
            }
        }
        .task(id: library.isLiveMode) {
            if library.isLiveMode {
                await library.loadTrendingTopics()
            }
        }
        .background(.canvas).navigationTitle("搜索")
        .searchable(text: $query, prompt: "作品、画师、标签或 ID")
        .onSubmit(of: .search) { library.remember(query) }
    }

    private func select(_ term: String) {
        query = term
        library.remember(term)
    }
}

struct ResultsView: View {
    let term: String
    var body: some View {
        ScrollView { SearchGrid(term: term) }.navigationTitle(term).background(.canvas)
    }
}

private struct SearchGrid: View {
    @Environment(Library.self) private var library
    let term: String

    @State private var results: [Artwork] = []
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if !library.isLiveMode {
                let works = library.catalog.works.filter { $0.matches(term) }
                if works.isEmpty { ContentUnavailableView.search(text: term) }
                else { ArtworkGrid(works: works) }
            } else if isLoading && results.isEmpty {
                ProgressView("正在搜索 Pixiv…")
                    .padding(.vertical, 64)
            } else if let errorMessage, results.isEmpty {
                ContentUnavailableView {
                    Label("搜索失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await runSearch() } }
                        .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if results.isEmpty {
                ContentUnavailableView.search(text: term)
            } else {
                ArtworkGrid(
                    works: results,
                    isLoadingMore: isPaging,
                    onLoadMore: { Task { await loadMore() } }
                )
            }
        }
        .task(id: "\(library.isLiveMode)-\(term)") {
            guard library.isLiveMode else { return }
            await runSearch()
        }
    }

    @MainActor
    private func runSearch() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await library.searchWorks(term: term)
            results = page.works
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
            let page = try await library.nextSearchPage(url: nextURL)
            var seen = Set(results.map(\.id))
            results.append(contentsOf: page.works.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }
}
