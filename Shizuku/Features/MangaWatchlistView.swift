import SwiftUI

struct MangaWatchlistView: View {
    @Environment(Library.self) private var library

    private var items: [MangaWatchlistItem] {
        library.displayedMangaWatchlist
    }

    var body: some View {
        ScrollView {
            if library.isLiveMode && library.mangaWatchlistLoading && items.isEmpty {
                ProgressView("正在加载漫画追更列表…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 80)
            } else if library.isLiveMode, let error = library.mangaWatchlistError, items.isEmpty {
                ContentUnavailableView {
                    Label("加载追更失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") {
                        Task { await library.loadMangaWatchlist(force: true) }
                    }
                    .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if items.isEmpty {
                ContentUnavailableView(
                    "暂无追更的漫画系列",
                    systemImage: "books.vertical",
                    description: Text("在带有系列标签的漫画作品详情页中进入系列目录并点击「加入追更」，就能在这里追踪更新。")
                )
                .padding(.vertical, 60)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        NavigationLink(value: item.seriesRoute) {
                            HStack(spacing: 12) {
                                Group {
                                    if let cover = item.cover {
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
                                .frame(width: 68, height: 90)
                                .clipShape(.rect(cornerRadius: 10))

                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.title)
                                        .font(.headline)
                                        .lineLimit(2)

                                    Text(item.authorName)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    HStack(spacing: 8) {
                                        Label("已发布 \(item.publishedCount) 话", systemImage: "books.vertical")
                                        if !item.lastPublishedDate.isEmpty {
                                            Text("· \(item.lastPublishedDate)")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(12)
                            .background(.regularMaterial, in: .rect(cornerRadius: 16))
                            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary, lineWidth: 0.6) }
                            .contentShape(.rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watchlistSeries-\(item.id)")
                        .onAppear {
                            if library.isLiveMode && idx >= max(items.count - 3, 0) {
                                Task { await library.loadMoreMangaWatchlist() }
                            }
                        }
                    }

                    if library.isLiveMode && library.mangaWatchlistPaging {
                        ProgressView()
                            .padding(.vertical, 10)
                    }
                }
                .padding(16)
            }
        }
        .background(.canvas)
        .navigationTitle("漫画追更")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if library.isLiveMode {
                await library.loadMangaWatchlist(force: true)
            }
        }
        .task(id: library.isLiveMode) {
            if library.isLiveMode {
                await library.loadMangaWatchlist()
            }
        }
    }
}
