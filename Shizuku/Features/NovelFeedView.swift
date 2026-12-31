import SwiftUI

struct NovelFeedView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library
    @State private var feed: NovelFeedKind = .recommended
    @State private var paneWidth: CGFloat = 0

    private var novels: [NovelItem] {
        library.displayedNovels(for: feed)
    }

    private var isLoading: Bool {
        library.isLiveMode && library.novelLoading.contains(feed)
    }

    private var errorMessage: String? {
        library.isLiveMode ? library.novelError[feed] : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(NovelFeedKind.allCases) { item in
                        let selected = item == feed
                        Button {
                            feed = item
                        } label: {
                            Text(item.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .foregroundStyle(selected ? Color.canvas : Color.primary)
                                .background {
                                    if selected {
                                        Capsule().fill(.primary)
                                    } else {
                                        Capsule().fill(.thinMaterial).stroke(.quaternary)
                                    }
                                }
                                .frame(minHeight: 34)
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("novelFeed-\(item.rawValue)")
                    }
                }
                .padding(.horizontal, 18)
            }
            .scrollIndicators(.hidden)

            if isLoading && novels.isEmpty {
                ProgressView("正在加载小说…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if let errorMessage, novels.isEmpty {
                ContentUnavailableView {
                    Label("小说加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task { await library.loadNovels(feed: feed, force: true) }
                    }
                    .buttonStyle(.glass)
                }
                .padding(.vertical, 40)
            } else if novels.isEmpty {
                ContentUnavailableView(
                    "暂无\(feed.rawValue)小说",
                    systemImage: "book.closed",
                    description: Text(library.isLiveMode ? "下拉刷新或切换其他小说频道试试。" : "当前离线示例下该分类暂无内容。")
                )
                .padding(.vertical, 40)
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
                    ForEach(Array(novels.enumerated()), id: \.element.id) { idx, novel in
                        NavigationLink(value: novel) {
                            NovelCard(novel: novel)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("novel-\(novel.id)")
                        .onAppear {
                            if library.isLiveMode && idx >= max(novels.count - 3, 0) {
                                Task { await library.loadMoreNovels(feed: feed) }
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
                .padding(.horizontal, horizontalSizeClass == .regular ? 24 : 16)

                if library.isLiveMode && library.novelPaging.contains(feed) {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
        .task(id: "\(library.isLiveMode)-\(feed.rawValue)") {
            if library.isLiveMode {
                await library.loadNovels(feed: feed)
            }
        }
    }
}

struct NovelCard: View {
    @Environment(Library.self) private var library
    let novel: NovelItem

    private var saved: Bool {
        library.isNovelBookmarked(novel)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let cover = novel.cover {
                    CroppedImage(media: cover)
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "book.closed")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 72, height: 100)
            .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 6) {
                if let series = novel.series {
                    Label(series.title, systemImage: "books.vertical")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.indigo)
                        .lineLimit(1)
                }

                Text(novel.title)
                    .font(.headline)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    Text(novel.authorName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text("· \(novel.textLength) 字")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if novel.pageCount > 1 {
                        Text("· \(novel.pageCount) 页")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let caption = PixivHTMLParser.attributedCaption(from: novel.caption) {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !novel.tags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(novel.tags.prefix(4), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(.thinMaterial, in: .capsule)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }

            Spacer(minLength: 0)

            Button {
                library.toggleNovelBookmark(novel)
            } label: {
                Image(systemName: saved ? "heart.fill" : "heart")
                    .font(.subheadline.bold())
                    .foregroundStyle(saved ? Color.pink : Color.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(saved ? "取消小说收藏" : "收藏小说")
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary, lineWidth: 0.6) }
        .contentShape(.rect(cornerRadius: 16))
    }
}
