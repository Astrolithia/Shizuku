import SwiftUI

struct CollectionView: View {
    @Environment(Library.self) private var library
    let isActivity: Bool
    let discover: () -> Void

    private var works: [Artwork] {
        if library.isLiveMode {
            return isActivity ? library.followingFeed : library.bookmarksFeed
        }
        return library.catalog.works.filter {
            isActivity ? library.following.contains($0.artist) : library.bookmarks.contains($0.id)
        }
    }

    private var isLoading: Bool {
        guard library.isLiveMode else { return false }
        return isActivity ? library.followingLoading : library.bookmarksLoading
    }

    private var errorMessage: String? {
        guard library.isLiveMode else { return nil }
        return isActivity ? library.followingError : library.bookmarksError
    }

    var body: some View {
        ScrollView {
            if !works.isEmpty {
                ArtworkGrid(
                    works: works,
                    isLoadingMore: library.isLiveMode && (isActivity ? library.followingPaging : library.bookmarksPaging),
                    onLoadMore: library.isLiveMode ? {
                        Task {
                            if isActivity {
                                await library.loadMoreFollowingFeed()
                            } else {
                                await library.loadMoreBookmarksFeed()
                            }
                        }
                    } : nil
                )
            }
        }
        .refreshable {
            guard library.isLiveMode else { return }
            if isActivity {
                await library.loadFollowingFeed(force: true)
            } else {
                await library.loadBookmarksFeed(force: true)
            }
        }
        .task(id: "\(library.isLiveMode)-\(isActivity)") {
            guard library.isLiveMode else { return }
            if isActivity {
                await library.loadFollowingFeed()
            } else {
                await library.loadBookmarksFeed()
            }
        }
        .overlay {
            if isLoading && works.isEmpty {
                ProgressView(isActivity ? "正在加载关注动态…" : "正在加载收藏…")
            } else if let errorMessage, works.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task {
                            if isActivity {
                                await library.loadFollowingFeed(force: true)
                            } else {
                                await library.loadBookmarksFeed(force: true)
                            }
                        }
                    }
                    .buttonStyle(.glass)
                }
            } else if works.isEmpty {
                ContentUnavailableView {
                    Label(isActivity ? "尚未关注画师" : "还没有收藏", systemImage: isActivity ? "person.2" : "heart")
                } description: {
                    Text(isActivity
                         ? "在作品详情中关注画师，就能在这里看到他们的作品。"
                         : (library.isLiveMode ? "轻点作品上的爱心，将它同步到 Pixiv 收藏。" : "轻点作品上的爱心，将它保存在本机。"))
                } actions: {
                    Button("去发现", action: discover).buttonStyle(.glass)
                }
            }
        }
        .navigationTitle(isActivity ? "动态" : "收藏").background(.canvas)
    }
}
