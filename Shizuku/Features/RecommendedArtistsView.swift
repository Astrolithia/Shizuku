import SwiftUI

struct RecommendedArtistsView: View {
    @Environment(Library.self) private var library

    private var users: [UserPreviewItem] {
        library.displayedRecommendedUsers
    }

    var body: some View {
        ScrollView {
            if library.isLiveMode && library.recommendedUsersLoading && users.isEmpty {
                ProgressView("正在加载推荐画师…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 80)
            } else if library.isLiveMode, let error = library.recommendedUsersError, users.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") {
                        Task { await library.loadRecommendedUsers(force: true) }
                    }
                    .buttonStyle(.glass)
                }
                .padding(.vertical, 48)
            } else if users.isEmpty {
                ContentUnavailableView("暂无推荐画师", systemImage: "person.2")
                    .padding(.vertical, 60)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(Array(users.enumerated()), id: \.element.id) { index, item in
                        UserPreviewCard(item: item)
                            .onAppear {
                                if library.isLiveMode && index >= max(users.count - 3, 0) {
                                    Task { await library.loadMoreRecommendedUsers() }
                                }
                            }
                    }

                    if library.isLiveMode && library.recommendedUsersPaging {
                        ProgressView()
                            .padding(.vertical, 10)
                    }
                }
                .padding(16)
            }
        }
        .background(.canvas)
        .navigationTitle("推荐画师")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if library.isLiveMode {
                await library.loadRecommendedUsers(force: true)
            }
        }
        .task(id: library.isLiveMode) {
            if library.isLiveMode {
                await library.loadRecommendedUsers()
            }
        }
    }
}
