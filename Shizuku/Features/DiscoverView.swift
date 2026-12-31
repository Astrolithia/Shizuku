import SwiftUI

struct DiscoverView: View {
    @Environment(Library.self) private var library
    @State private var selected: DiscoverFeedKind = .recommended
    @State private var index = 0
    @AppStorage("grid.columns") private var columns = 3

    let onOpenAccount: () -> Void

    private let categories: [DiscoverFeedKind] = [
        .recommended, .illustration, .manga, .novel, .spotlight, .latest
    ]

    private var activeWorks: [Artwork] {
        if library.isLiveMode {
            return library.discoverWorks[selected] ?? []
        }
        return library.catalog.works
    }

    private var featuredIndex: Int {
        guard !activeWorks.isEmpty else { return 0 }
        return min(index, activeWorks.count - 1)
    }

    private var gridEntries: [Artwork] {
        if library.isLiveMode {
            guard !activeWorks.isEmpty else { return [] }
            let heroID = activeWorks[featuredIndex].id
            return activeWorks.filter { $0.id != heroID }
        }
        let works = library.catalog.works
        switch selected {
        case .recommended:
            return works.filter { $0.id != works[featuredIndex].id }
        case .manga, .novel:
            return []
        case .spotlight:
            return works.filter { $0.tags.contains("海边") }
        case .illustration:
            return works.sorted { $0.artist < $1.artist }
        case .latest:
            return works
        }
    }

    private var isLoading: Bool {
        library.isLiveMode && library.discoverLoading.contains(selected)
    }

    private var currentError: String? {
        library.isLiveMode ? library.discoverError[selected] : nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if !activeWorks.isEmpty {
                    FeaturedArtwork(
                        works: activeWorks,
                        index: Binding(
                            get: { featuredIndex },
                            set: { index = $0 }
                        ),
                        isLiveMode: library.isLiveMode,
                        onRefresh: {
                            if library.isLiveMode {
                                Task { await library.loadDiscover(selected, force: true) }
                            } else {
                                index = (featuredIndex + 1) % activeWorks.count
                            }
                        },
                        onOpenAccount: onOpenAccount
                    )
                } else {
                    topBarFallback
                }

                Chips(labels: categories.map(\.rawValue), selected: selected.rawValue) { raw in
                    if let next = DiscoverFeedKind(rawValue: raw) {
                        selected = next
                        index = 0
                    }
                }
                .padding(.vertical, 12)

                bodyContent

                footerView
            }
        }
        .refreshable {
            if library.isLiveMode {
                await library.loadDiscover(selected, force: true)
            }
        }
        .task(id: "\(library.isLiveMode)-\(selected.rawValue)") {
            index = 0
            if library.isLiveMode {
                await library.loadDiscover(selected)
            }
        }
        .background(.canvas)
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private var bodyContent: some View {
        if isLoading && activeWorks.isEmpty {
            ProgressView("正在加载 Pixiv 推荐…")
                .padding(.vertical, 72)
        } else if let currentError, activeWorks.isEmpty {
            ContentUnavailableView {
                Label("加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(currentError)
            } actions: {
                Button("重试") {
                    Task { await library.loadDiscover(selected, force: true) }
                }
                .buttonStyle(.glass)
            }
            .padding(.vertical, 48)
        } else if selected == .novel {
            ContentUnavailableView(
                "暂未接入小说流",
                systemImage: "books.vertical",
                description: Text(library.isLiveMode ? "当前已接入插画、漫画与新作接口，小说阅读将在后续版本补充。" : "当前为离线预览，仅提供插画。")
            )
            .padding(.vertical, 36)
        } else if gridEntries.isEmpty {
            ContentUnavailableView(
                "暂无\(selected.rawValue)内容",
                systemImage: "photo.on.rectangle.angled",
                description: Text(library.isLiveMode ? "下拉刷新或切换其他分类试试。" : "当前为离线预览，仅提供插画。")
            )
            .padding(.vertical, 36)
        } else {
            GridHeading(
                title: selected == .recommended ? "为你推荐" : (selected == .spotlight && !library.isLiveMode ? "海边特辑" : selected.rawValue),
                columns: $columns
            )
            ArtworkGrid(
                works: gridEntries,
                columns: columns,
                isLoadingMore: library.discoverPaging.contains(selected),
                onLoadMore: library.isLiveMode ? {
                    Task { await library.loadMoreDiscover(selected) }
                } : nil
            )
        }
    }

    @ViewBuilder
    private var footerView: some View {
        if library.isLiveMode {
            Text("已连接 Pixiv · \(library.auth.account?.name ?? "")")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
        } else {
            Button(action: onOpenAccount) {
                Label("离线示例 · 登录 Pixiv 查看真实推荐", systemImage: "person.crop.circle.badge.plus")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding()
            .accessibilityIdentifier("discoverLoginPrompt")
        }
    }

    private var topBarFallback: some View {
        HStack {
            Text("发现")
                .font(.largeTitle.bold())
            Spacer()
            DiscoverTopControls(
                isSignedIn: library.isLiveMode,
                onRefresh: {
                    Task { await library.loadDiscover(selected, force: true) }
                },
                onOpenAccount: onOpenAccount
            )
        }
        .padding(.horizontal, 18)
        .padding(.top, 64)
        .padding(.bottom, 8)
    }
}

private struct DiscoverTopControls: View {
    let isSignedIn: Bool
    let onRefresh: () -> Void
    let onOpenAccount: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onRefresh) {
                Label("刷新", systemImage: "arrow.clockwise")
                    .frame(width: 46, height: 44).contentShape(.rect)
            }
            Button(action: onOpenAccount) {
                Label(
                    isSignedIn ? "Pixiv 账号" : "登录 Pixiv",
                    systemImage: isSignedIn ? "person.crop.circle.fill" : "person.crop.circle"
                )
                .frame(width: 46, height: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("openAccount")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .padding(.horizontal, 4)
        .glassEffect()
    }
}

private struct FeaturedArtwork: View {
    let works: [Artwork]
    @Binding var index: Int
    let isLiveMode: Bool
    let onRefresh: () -> Void
    let onOpenAccount: () -> Void

    var body: some View {
        let work = works[index]
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                DiscoverTopControls(
                    isSignedIn: isLiveMode,
                    onRefresh: onRefresh,
                    onOpenAccount: onOpenAccount
                )
            }
            Spacer(minLength: 46)
            HStack(alignment: .bottom) {
                Label(isLiveMode ? "Pixiv 推荐 · 插画" : "今日推荐 · 插画", systemImage: "circle.fill")
                    .font(.footnote.weight(.medium)).labelStyle(SpotLabel())
                Spacer()
                HStack(spacing: 0) {
                    ForEach(works.indices.prefix(3), id: \.self) { i in
                        Button { index = i } label: {
                            CroppedImage(media: works[i].media)
                                .frame(width: 29, height: 39)
                                .clipShape(.rect(cornerRadius: 6))
                                .padding(2)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(.primary, lineWidth: i == index ? 2 : 0)
                                }
                                .frame(width: 44, height: 46).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityLabel(works[i].title)
                    }
                }
            }
            Text(work.title).font(.largeTitle.bold()).lineLimit(2)
            HStack {
                Avatar(work: work, size: 24)
                Text(work.artist).fontWeight(.semibold)
                if !work.date.isEmpty {
                    Text("·  \(work.date)").foregroundStyle(.secondary)
                }
            }.font(.subheadline)
            HStack(spacing: 8) {
                NavigationLink(value: work) {
                    Label("查看作品", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(.canvas).background(.primary, in: .capsule)
                }
                .buttonStyle(.plain).accessibilityIdentifier("openFeatured")
                BookmarkButton(work: work)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 18).padding(.top, 64).padding(.bottom, 8)
        .frame(minHeight: 398)
        .background {
            CroppedImage(media: work.media)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.32),
                            .init(color: Color.canvas.opacity(0.83), location: 0.62),
                            .init(color: .canvas, location: 0.87)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
    }
}

private struct SpotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(.pink)
            configuration.title
        }
    }
}
