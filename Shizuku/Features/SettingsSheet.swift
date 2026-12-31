import SwiftUI

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.pixivImageLoader) private var loader
    @Environment(AppSettings.self) private var settings
    @Environment(LocalRecordsStore.self) private var records
    @Environment(AuthSession.self) private var auth
    @Environment(Library.self) private var library

    let onOpenAccount: () -> Void

    @State private var cacheStats: ImageCacheStats?
    @State private var isClearingCache = false
    @State private var cacheBanner: String?
    @State private var selectedSection: SettingsCategory? = .general

    private enum SettingsCategory: String, CaseIterable, Identifiable, Hashable {
        case general = "账号与外观"
        case history = "浏览历史"
        case downloads = "下载任务"
        case filters = "内容过滤与屏蔽"
        case storage = "画质、缓存与关于"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .general: "person.crop.circle"
            case .history: "clock.arrow.circlepath"
            case .downloads: "arrow.down.circle"
            case .filters: "eye.slash"
            case .storage: "internaldrive"
            }
        }
    }

    private var appVersionText: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.9.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                regularSplitSettings
            } else {
                compactSettings
            }
        }
        .tint(settings.accentColor.color)
        .preferredColorScheme(settings.appearance.colorScheme)
        .task {
            cacheStats = await loader.cacheStats()
        }
    }

    // MARK: - iPad Native Split Settings

    private var regularSplitSettings: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selectedSection) { category in
                LabeledContent {
                    if let badge = badgeText(for: category) {
                        Text(badge)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label(category.rawValue, systemImage: category.systemImage)
                }
                .tag(category)
                .accessibilityIdentifier("settingsSidebar-\(category.rawValue)")
            }
            .listStyle(.sidebar)
            .navigationTitle("设置")
        } detail: {
            NavigationStack {
                regularDetailPane(for: selectedSection ?? .general)
                    .navigationDestination(for: Artwork.self) { ArtworkDetail(work: $0) }
                    .navigationDestination(for: ArtistRoute.self) { ArtistProfileView(route: $0) }
                    .navigationDestination(for: UserConnectionRoute.self) { UserConnectionsView(route: $0) }
                    .navigationDestination(for: MangaSeriesRoute.self) { MangaSeriesView(route: $0) }
                    .navigationDestination(for: String.self) { ResultsView(term: $0) }
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { dismiss() }
                                .accessibilityIdentifier("closeSettingsSheet")
                        }
                    }
            }
        }
        .frame(minWidth: 700, minHeight: 560)
    }

    @ViewBuilder
    private func regularDetailPane(for category: SettingsCategory) -> some View {
        switch category {
        case .general:
            Form {
                accountSection
                appearanceSection
            }
            .navigationTitle("账号与外观")
            .navigationBarTitleDisplayMode(.inline)

        case .history:
            BrowsingHistoryView()

        case .downloads:
            DownloadCenterView()

        case .filters:
            ContentFilterSettingsView()

        case .storage:
            Form {
                imageQualitySection
                cacheSection
                aboutSection
            }
            .navigationTitle("画质、缓存与关于")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func badgeText(for category: SettingsCategory) -> String? {
        switch category {
        case .general:
            auth.savedAccounts.count > 1 ? "\(auth.savedAccounts.count) 账号" : nil
        case .history:
            records.history.isEmpty ? nil : "\(records.history.count)"
        case .downloads:
            records.downloads.isEmpty ? nil : "\(records.downloads.count)"
        case .filters:
            settings.totalBlockedRulesCount > 0 ? "\(settings.totalBlockedRulesCount)" : nil
        case .storage:
            nil
        }
    }

    // MARK: - iPhone / Compact Settings

    private var compactSettings: some View {
        NavigationStack {
            Form {
                accountSection

                Section("本地记录") {
                    NavigationLink {
                        BrowsingHistoryView()
                    } label: {
                        LabeledContent {
                            Text("\(records.history.count) 条")
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("浏览历史", systemImage: "clock.arrow.circlepath")
                        }
                    }
                    .accessibilityIdentifier("settingsHistoryLink")

                    NavigationLink {
                        DownloadCenterView()
                    } label: {
                        LabeledContent {
                            Text("\(records.downloads.count) 项")
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("下载任务", systemImage: "arrow.down.circle")
                        }
                    }
                    .accessibilityIdentifier("settingsDownloadsLink")
                }

                appearanceSection
                imageQualitySection

                Section("内容分级与本地屏蔽") {
                    NavigationLink {
                        ContentFilterSettingsView()
                    } label: {
                        LabeledContent {
                            Text(settings.totalBlockedRulesCount > 0 ? "\(settings.totalBlockedRulesCount) 条屏蔽" : "分级过滤")
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("内容过滤与屏蔽管理", systemImage: "eye.slash")
                        }
                    }
                    .accessibilityIdentifier("settingsContentFilterLink")
                }

                cacheSection
                aboutSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Artwork.self) { ArtworkDetail(work: $0) }
            .navigationDestination(for: ArtistRoute.self) { ArtistProfileView(route: $0) }
            .navigationDestination(for: UserConnectionRoute.self) { UserConnectionsView(route: $0) }
            .navigationDestination(for: MangaSeriesRoute.self) { MangaSeriesView(route: $0) }
            .navigationDestination(for: String.self) { ResultsView(term: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("closeSettingsSheet")
                }
            }
        }
    }

    // MARK: - Shared Sections

    private var accountSection: some View {
        Section("账号与多账号管理") {
            Button {
                dismiss()
                onOpenAccount()
            } label: {
                HStack(spacing: 12) {
                    if let account = auth.account, auth.isSignedIn {
                        Avatar(url: account.avatarURL, fallbackInitial: String(account.name.prefix(1)), size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(
                                auth.savedAccounts.count > 1
                                    ? "@\(account.account) · 已保存 \(auth.savedAccounts.count) 个账号"
                                    : "@\(account.account) · 管理或添加多账号"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.title2)
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("登录 Pixiv 账号")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("支持 OAuth、Refresh Token 与多账号切换")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settingsAccountButton")
        }
    }

    private var appearanceSection: some View {
        @Bindable var bindableSettings = settings
        return Section("外观与主题") {
            Picker("外观模式", selection: $bindableSettings.appearance) {
                ForEach(AppAppearance.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settingsAppearancePicker")

            VStack(alignment: .leading, spacing: 10) {
                Text("强调色")
                    .font(.subheadline)
                HStack(spacing: 12) {
                    ForEach(AppAccentColor.allCases) { accent in
                        let selected = settings.accentColor == accent
                        Button {
                            settings.accentColor = accent
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(accent.color)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if selected {
                                            Image(systemName: "checkmark")
                                                .font(.caption2.bold())
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay {
                                        Circle().strokeBorder(.primary.opacity(selected ? 0.45 : 0.12), lineWidth: selected ? 2 : 1)
                                    }
                                Text(accent.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(selected ? .primary : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("accentColor-\(accent.rawValue)")
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var imageQualitySection: some View {
        @Bindable var bindableSettings = settings
        return Section {
            Picker("图片画质档位", selection: $bindableSettings.imageQuality) {
                ForEach(ImageQualityPreset.allCases) { preset in
                    Text(preset.rawValue).tag(preset)
                }
            }
            .tint(settings.accentColor.color)
            .id(settings.accentColor)
            .accessibilityIdentifier("settingsImageQualityPicker")
        } header: {
            Text("图片与网络")
        } footer: {
            Text(settings.imageQuality.description)
        }
    }

    private var cacheSection: some View {
        Section {
            LabeledContent("图片缓存占用") {
                Text(formattedBytes(cacheStats?.totalBytes ?? 0))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settingsCacheSizeText")
            }

            LabeledContent("内存已缓存图片") {
                Text("\(cacheStats?.memoryCount ?? 0) 张")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button(role: .destructive) {
                Task { await clearImageCache() }
            } label: {
                HStack {
                    Label("清理图片缓存", systemImage: "trash")
                    Spacer()
                    if isClearingCache {
                        ProgressView()
                    }
                }
            }
            .disabled(isClearingCache)
            .accessibilityIdentifier("clearImageCacheButton")

            if let cacheBanner {
                Text(cacheBanner)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        } header: {
            Text("缓存管理")
        }
    }

    private var aboutSection: some View {
        Section("关于 Shizuku · 雫") {
            LabeledContent("版本", value: appVersionText)
            LabeledContent("连接模式", value: library.isLiveMode ? "Pixiv 实时在线" : "本地离线示例")
        }
    }

    private func formattedBytes(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(bytes, 0)), countStyle: .file)
    }

    @MainActor
    private func clearImageCache() async {
        isClearingCache = true
        defer { isClearingCache = false }
        await loader.clearAllCaches()
        cacheStats = await loader.cacheStats()
        cacheBanner = "已清理全部内存与磁盘图片缓存"
    }
}
