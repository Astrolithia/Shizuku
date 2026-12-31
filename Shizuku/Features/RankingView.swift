import SwiftUI

struct RankingView: View {
    @Environment(Library.self) private var library
    @State private var period = RankingPeriod.day

    let onOpenAccount: () -> Void

    private var works: [Artwork] {
        if library.isLiveMode {
            return library.rankingWorks[period] ?? []
        }
        return library.catalog.ranking(for: period)
    }

    private var isLoading: Bool {
        library.isLiveMode && library.rankingLoading.contains(period)
    }

    private var currentError: String? {
        library.isLiveMode ? library.rankingError[period] : nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 15) {
                Chips(labels: RankingPeriod.allCases.map(\.rawValue), selected: period.rawValue) {
                    period = RankingPeriod(rawValue: $0) ?? .day
                }
                HStack {
                    Text("插画").font(.title3.bold())
                    Spacer()
                    if library.isLiveMode {
                        Text("Pixiv 实时榜单").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("示例榜单 · 去登录", action: onOpenAccount)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)

                if isLoading && works.isEmpty {
                    ProgressView("正在加载排行榜…")
                        .padding(.vertical, 80)
                } else if let currentError, works.isEmpty {
                    ContentUnavailableView {
                        Label("排行榜加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(currentError)
                    } actions: {
                        Button("重试") {
                            Task { await library.loadRanking(period, force: true) }
                        }
                        .buttonStyle(.glass)
                    }
                    .padding(.vertical, 48)
                } else if let winner = works.first {
                    NavigationLink(value: winner) {
                        Color.clear.aspectRatio(1.8, contentMode: .fit)
                            .overlay { CroppedImage(media: winner.media) }
                            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .center, endPoint: .bottom) }
                            .overlay(alignment: .topLeading) { RankBadge(rank: 1).padding(12) }
                            .overlay(alignment: .bottomLeading) {
                                VStack(alignment: .leading) {
                                    Text(winner.title).font(.title2.bold())
                                    Text(winner.artist).font(.subheadline)
                                }.foregroundStyle(.white).padding()
                            }
                            .clipShape(.rect(cornerRadius: 15))
                            .padding(4).background(.thinMaterial, in: .rect(cornerRadius: 19))
                            .contentShape(.rect(cornerRadius: 19))
                    }
                    .id(winner.id)
                    .buttonStyle(.plain).padding(.horizontal, 14)
                    .accessibilityIdentifier("winner-\(winner.id)")

                    ArtworkGrid(
                        works: Array(works.dropFirst()),
                        columns: 2,
                        firstRank: 2,
                        isLoadingMore: library.rankingPaging.contains(period),
                        onLoadMore: library.isLiveMode ? {
                            Task { await library.loadMoreRanking(period) }
                        } : nil
                    )
                } else {
                    ContentUnavailableView("暂无榜单数据", systemImage: "trophy")
                        .padding(.vertical, 64)
                }
            }
        }
        .refreshable {
            if library.isLiveMode {
                await library.loadRanking(period, force: true)
            }
        }
        .task(id: "\(library.isLiveMode)-\(period.rawValue)") {
            if library.isLiveMode {
                await library.loadRanking(period)
            }
        }
        .navigationTitle("排行榜").background(.canvas)
    }
}
