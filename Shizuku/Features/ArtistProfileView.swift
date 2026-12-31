import SwiftUI

struct ArtistProfileView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library

    let route: ArtistRoute

    @State private var profile: ArtistProfile?
    @State private var selectedType: ArtistWorkType = .illust
    @State private var worksByType: [ArtistWorkType: [Artwork]] = [:]
    @State private var nextURLByType: [ArtistWorkType: URL] = [:]
    @State private var isLoadingProfile = false
    @State private var isLoadingWorks = false
    @State private var isPagingWorks = false
    @State private var profileError: String?
    @State private var worksError: String?
    @State private var expandBio = false
    @State private var paneWidth: CGFloat = 0

    private var usesWideDossierLayout: Bool {
        horizontalSizeClass == .regular && paneWidth >= 820 && !dynamicTypeSize.isAccessibilitySize
    }

    private var currentWorks: [Artwork] {
        worksByType[selectedType] ?? []
    }

    private var isFollowing: Bool {
        library.isFollowing(userID: profile?.id ?? route.id, artistName: profile?.name ?? route.name)
    }

    private var currentFollowVisibility: PixivVisibility {
        library.followVisibility(userID: profile?.id ?? route.id, artistName: profile?.name ?? route.name)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                headerBanner

                if usesWideDossierLayout {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 16) {
                            wideIdentityHeader
                            statsBar

                            if let bio = profile?.bio, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                bioSection(bio)
                            }

                            if let profile, !infoBadges(for: profile).isEmpty {
                                infoBadgesStrip(for: profile)
                            }
                        }
                        .padding(20)
                        .background(.regularMaterial, in: .rect(cornerRadius: 24))
                        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.quaternary) }
                        .frame(width: 332)

                        VStack(alignment: .leading, spacing: 14) {
                            Picker("作品类型", selection: $selectedType) {
                                ForEach(ArtistWorkType.allCases) { type in
                                    Text(workTypeTitle(type)).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 320)
                            .padding(.horizontal, 20)
                            .accessibilityIdentifier("artistWorkTypePicker")

                            worksContent
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, 24)
                    .padding(.trailing, 8)
                    .padding(.top, -28)
                    .padding(.bottom, 28)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        identityRow
                        statsBar

                        if let bio = profile?.bio, !bio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            bioSection(bio)
                        }

                        if let profile, !infoBadges(for: profile).isEmpty {
                            infoBadgesStrip(for: profile)
                        }

                        Picker("作品类型", selection: $selectedType) {
                            ForEach(ArtistWorkType.allCases) { type in
                                Text(workTypeTitle(type)).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("artistWorkTypePicker")
                    }
                    .padding(20)
                    .background(.regularMaterial, in: .rect(cornerRadius: 26))
                    .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.quaternary) }
                    .padding(.top, -28)

                    worksContent
                        .padding(.top, 14)
                        .padding(.bottom, 24)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
        }
        .background(.canvas)
        .ignoresSafeArea(edges: .top)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(profile?.name ?? route.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .refreshable {
            await loadAll(force: true)
        }
        .task(id: "\(library.isLiveMode)-\(route.id ?? -1)-\(route.name)") {
            await loadAll(force: false)
        }
        .task(id: selectedType) {
            await loadWorks(for: selectedType, force: false)
        }
    }

    private var headerBanner: some View {
        ZStack(alignment: .bottom) {
            Group {
                if let bg = profile?.background {
                    CroppedImage(media: bg)
                } else if let avatar = profile?.avatar ?? route.avatar {
                    CroppedImage(media: avatar)
                        .scaleEffect(1.12)
                        .blur(radius: 18)
                } else {
                    LinearGradient(
                        colors: [.blue.opacity(0.35), .indigo.opacity(0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
            .frame(height: horizontalSizeClass == .regular ? 240 : 220)
            .clipped()

            LinearGradient(
                colors: [.clear, .canvas.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 110)
        }
        .frame(maxWidth: .infinity)
    }

    private var wideIdentityHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                avatarView

                VStack(alignment: .leading, spacing: 4) {
                    Text(profile?.name ?? route.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                        .accessibilityIdentifier("artistProfileName")

                    if let account = profile?.account, !account.isEmpty {
                        Text("@\(account)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            followControls
        }
    }

    private var identityRow: some View {
        HStack(alignment: .center, spacing: 14) {
            avatarView

            VStack(alignment: .leading, spacing: 4) {
                Text(profile?.name ?? route.name)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .accessibilityIdentifier("artistProfileName")

                if let account = profile?.account, !account.isEmpty {
                    Text("@\(account)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            followControls
                .layoutPriority(1)
        }
    }

    private var avatarView: some View {
        Group {
            if let avatar = profile?.avatar ?? route.avatar {
                CroppedImage(media: avatar)
            } else {
                Circle()
                    .fill(.quaternary)
                    .overlay {
                        Text(String((profile?.name ?? route.name).prefix(1)))
                            .font(.title2.bold())
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(.background, lineWidth: 2.5) }
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private var followControls: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
                Button {
                    Task {
                        await library.setFollow(
                            userID: profile?.id ?? route.id,
                            artistName: profile?.name ?? route.name,
                            followed: !isFollowing,
                            visibility: .public
                        )
                    }
                } label: {
                    Label(
                        isFollowing
                            ? (currentFollowVisibility == .private ? "私密关注" : "已关注")
                            : "关注",
                        systemImage: isFollowing
                            ? (currentFollowVisibility == .private ? "lock.fill" : "checkmark")
                            : "plus"
                    )
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .foregroundStyle(.canvas)
                    .shizukuGlassCapsule(interactive: true, prominent: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("artistFollowButton")

                Menu {
                    Button {
                        Task {
                            await library.setFollow(
                                userID: profile?.id ?? route.id,
                                artistName: profile?.name ?? route.name,
                                followed: true,
                                visibility: .public
                            )
                        }
                    } label: {
                        Label("公开关注", systemImage: "globe")
                    }

                    Button {
                        Task {
                            await library.setFollow(
                                userID: profile?.id ?? route.id,
                                artistName: profile?.name ?? route.name,
                                followed: true,
                                visibility: .private
                            )
                        }
                    } label: {
                        Label("非公开关注（私密）", systemImage: "lock")
                    }

                    if isFollowing {
                        Divider()
                        Button(role: .destructive) {
                            Task {
                                await library.setFollow(
                                    userID: profile?.id ?? route.id,
                                    artistName: profile?.name ?? route.name,
                                    followed: false,
                                    visibility: .public
                                )
                            }
                        } label: {
                            Label("取消关注", systemImage: "person.badge.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.bold())
                        .frame(width: 36, height: 36)
                        .contentShape(.circle)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("更多关注选项")
                .accessibilityIdentifier("artistFollowMenu")
            }
        }
    }

    private var statsBar: some View {
        HStack(spacing: 10) {
            statPill(title: "插画", value: "\(profile?.totalIllusts ?? currentWorks.count)")
            statPill(title: "漫画", value: "\(profile?.totalManga ?? 0)")

            NavigationLink(
                value: UserConnectionRoute(
                    userID: profile?.id ?? route.id,
                    artistName: profile?.name ?? route.name,
                    initialKind: .following
                )
            ) {
                statPill(title: "关注", value: "\(profile?.totalFollowUsers ?? 0)", interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("artistFollowingLink")

            NavigationLink(
                value: UserConnectionRoute(
                    userID: profile?.id ?? route.id,
                    artistName: profile?.name ?? route.name,
                    initialKind: .followers
                )
            ) {
                statPill(title: "粉丝", value: "查看", interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("artistFollowersLink")
        }
    }

    private func statPill(title: String, value: String, interactive: Bool = false) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.bold())
                .monospacedDigit()
                .foregroundStyle(.primary)
            HStack(spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if interactive {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.thinMaterial, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary, lineWidth: 0.6) }
        .contentShape(.rect(cornerRadius: 12))
    }

    private func bioSection(_ bio: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(bio)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(expandBio ? nil : 3)
                .textSelection(.enabled)

            if bio.count > 80 || bio.contains("\n") {
                Button(expandBio ? "收起简介" : "展开全部简介") {
                    withAnimation(.snappy) { expandBio.toggle() }
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
        }
    }

    private struct ProfileBadge {
        let label: String
        let symbol: String
        let url: URL?
    }

    private func infoBadges(for profile: ArtistProfile) -> [ProfileBadge] {
        var items: [ProfileBadge] = []
        if let region = profile.region {
            items.append(ProfileBadge(label: region, symbol: "mappin.and.ellipse", url: nil))
        }
        if let job = profile.job {
            items.append(ProfileBadge(label: job, symbol: "briefcase", url: nil))
        }
        if let twitter = profile.twitterAccount {
            items.append(ProfileBadge(label: "@\(twitter)", symbol: "at", url: profile.twitterURL))
        }
        if let webpage = profile.webpage {
            items.append(ProfileBadge(label: webpage.host() ?? "主页", symbol: "safari", url: webpage))
        }
        return items
    }

    private func infoBadgesStrip(for profile: ArtistProfile) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(infoBadges(for: profile), id: \.label) { item in
                    if let url = item.url {
                        Link(destination: url) {
                            Label(item.label, systemImage: item.symbol)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.thinMaterial, in: .capsule)
                        }
                    } else {
                        Label(item.label, systemImage: item.symbol)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.thinMaterial, in: .capsule)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var worksContent: some View {
        if isLoadingWorks && currentWorks.isEmpty {
            ProgressView("正在加载画师作品…")
                .padding(.vertical, 48)
        } else if let worksError, currentWorks.isEmpty {
            ContentUnavailableView {
                Label("加载作品失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(worksError)
            } actions: {
                Button("重试") { Task { await loadWorks(for: selectedType, force: true) } }
                    .buttonStyle(.glass)
            }
            .padding(.vertical, 32)
        } else if let profileError, profile == nil {
            ContentUnavailableView {
                Label("加载画师资料失败", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text(profileError)
            } actions: {
                Button("重试") { Task { await loadAll(force: true) } }
                    .buttonStyle(.glass)
            }
            .padding(.vertical, 32)
        } else if currentWorks.isEmpty {
            ContentUnavailableView(
                selectedType == .illust ? "暂无插画作品" : "暂无漫画作品",
                systemImage: "photo.on.rectangle.angled"
            )
            .padding(.vertical, 36)
        } else {
            ArtworkGrid(
                works: currentWorks,
                isLoadingMore: isPagingWorks,
                onLoadMore: {
                    Task { await loadMoreWorks(for: selectedType) }
                }
            )
        }
    }

    private func workTypeTitle(_ type: ArtistWorkType) -> String {
        guard let profile else { return type.title }
        return switch type {
        case .illust: "插画 (\(profile.totalIllusts))"
        case .manga: "漫画 (\(profile.totalManga))"
        }
    }

    @MainActor
    private func loadAll(force: Bool) async {
        async let profileTask: Void = loadProfile(force: force)
        async let worksTask: Void = loadWorks(for: selectedType, force: force)
        _ = await (profileTask, worksTask)
    }

    @MainActor
    private func loadProfile(force: Bool) async {
        if !force, profile != nil { return }
        guard !isLoadingProfile else { return }
        isLoadingProfile = true
        profileError = nil
        defer { isLoadingProfile = false }

        do {
            profile = try await library.loadArtistProfile(route: route)
        } catch is CancellationError {
            return
        } catch {
            profileError = error.localizedDescription
        }
    }

    @MainActor
    private func loadWorks(for type: ArtistWorkType, force: Bool) async {
        if !force, worksByType[type] != nil { return }
        guard !isLoadingWorks else { return }
        isLoadingWorks = true
        worksError = nil
        defer { isLoadingWorks = false }

        do {
            let page = try await library.loadArtistWorks(route: route, type: type)
            worksByType[type] = page.works
            nextURLByType[type] = page.nextURL
        } catch is CancellationError {
            return
        } catch {
            worksError = error.localizedDescription
        }
    }

    @MainActor
    private func loadMoreWorks(for type: ArtistWorkType) async {
        guard let nextURL = nextURLByType[type], !isPagingWorks, !isLoadingWorks else { return }
        isPagingWorks = true
        defer { isPagingWorks = false }

        do {
            let page = try await library.loadNextFeedPage(url: nextURL)
            var existing = worksByType[type] ?? []
            var seen = Set(existing.map(\.id))
            existing.append(contentsOf: page.works.filter { seen.insert($0.id).inserted })
            worksByType[type] = existing
            nextURLByType[type] = page.nextURL
        } catch {
            return
        }
    }
}
