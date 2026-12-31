import SwiftUI

struct UserConnectionsView: View {
    @Environment(Library.self) private var library

    let route: UserConnectionRoute

    @State private var kind: UserConnectionKind
    @State private var visibility: PixivVisibility = .public
    @State private var users: [UserPreviewItem] = []
    @State private var nextURL: URL?
    @State private var isLoading = false
    @State private var isPaging = false
    @State private var errorMessage: String?

    init(route: UserConnectionRoute) {
        self.route = route
        _kind = State(initialValue: route.initialKind)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("关系类型", selection: $kind) {
                    ForEach(UserConnectionKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("connectionsKindPicker")

                if kind == .following && library.isLiveMode {
                    Picker("关注可见性", selection: $visibility) {
                        ForEach(PixivVisibility.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                }

                if isLoading && users.isEmpty {
                    ProgressView("正在加载\(kind.title)列表…")
                        .padding(.vertical, 60)
                } else if let errorMessage, users.isEmpty {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") { Task { await load(force: true) } }
                            .buttonStyle(.glass)
                    }
                    .padding(.vertical, 48)
                } else if users.isEmpty {
                    ContentUnavailableView(kind.emptyTitle, systemImage: "person.2")
                        .padding(.vertical, 48)
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(Array(users.enumerated()), id: \.element.id) { index, item in
                            UserPreviewCard(item: item)
                                .onAppear {
                                    if index >= max(users.count - 3, 0) {
                                        Task { await loadMore() }
                                    }
                                }
                        }

                        if isPaging {
                            ProgressView()
                                .padding(.vertical, 10)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
            .padding(.top, 8)
        }
        .background(.canvas)
        .navigationTitle("\(route.artistName)的\(kind.title)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await load(force: true)
        }
        .task(id: "\(kind.rawValue)-\(visibility.rawValue)-\(library.isLiveMode)") {
            await load(force: true)
        }
    }

    @MainActor
    private func load(force: Bool) async {
        if !force, !users.isEmpty { return }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let page = try await library.loadUserConnections(
                userID: route.userID,
                artistName: route.artistName,
                kind: kind,
                visibility: visibility
            )
            users = page.users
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
            let page = try await library.loadNextUserConnections(url: nextURL)
            var seen = Set(users.map(\.id))
            users.append(contentsOf: page.users.filter { seen.insert($0.id).inserted })
            self.nextURL = page.nextURL
        } catch {
            return
        }
    }
}

private struct UserPreviewCard: View {
    @Environment(Library.self) private var library
    let item: UserPreviewItem

    private var isFollowed: Bool {
        library.isFollowing(userID: item.route.id, artistName: item.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                NavigationLink(value: item.route) {
                    HStack(spacing: 10) {
                        Group {
                            if let avatar = item.avatar {
                                CroppedImage(media: avatar)
                            } else {
                                Circle()
                                    .fill(.quaternary)
                                    .overlay {
                                        Text(String(item.name.prefix(1)))
                                            .font(.headline)
                                            .foregroundStyle(.secondary)
                                    }
                            }
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(.circle)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.headline)
                                .lineLimit(1)
                            if !item.account.isEmpty {
                                Text("@\(item.account)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task {
                        await library.setFollow(
                            userID: item.route.id,
                            artistName: item.name,
                            followed: !isFollowed,
                            visibility: .public
                        )
                    }
                } label: {
                    Label(isFollowed ? "已关注" : "关注", systemImage: isFollowed ? "checkmark" : "plus")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .foregroundStyle(isFollowed ? Color.primary : Color.canvas)
                        .background {
                            if isFollowed {
                                Capsule().fill(.thinMaterial).stroke(.quaternary)
                            } else {
                                Capsule().fill(.primary)
                            }
                        }
                }
                .buttonStyle(.plain)
            }

            if !item.works.isEmpty {
                HStack(spacing: 6) {
                    ForEach(item.works.prefix(3)) { work in
                        NavigationLink(value: work) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { CroppedImage(media: work.media) }
                                .clipShape(.rect(cornerRadius: 10))
                                .contentShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.quaternary, lineWidth: 0.6) }
    }
}
