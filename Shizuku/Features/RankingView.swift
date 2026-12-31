import SwiftUI

struct RankingView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(Library.self) private var library
    @State private var period = RankingPeriod.day
    @State private var selectedDate: Date?
    @State private var showDateSheet = false
    @State private var showR18Modes = false
    @State private var paneWidth: CGFloat = 0

    let onOpenAccount: () -> Void

    private var usesPodiumLayout: Bool {
        horizontalSizeClass == .regular && paneWidth >= 720 && !dynamicTypeSize.isAccessibilitySize
    }

    private var availablePeriods: [RankingPeriod] {
        showR18Modes ? RankingPeriod.allCases : RankingPeriod.standardCases
    }

    private var works: [Artwork] {
        if library.isLiveMode {
            return library.rankingWorks(for: period, date: selectedDate)
        }
        return library.catalog.ranking(for: period)
    }

    private var isLoading: Bool {
        library.isLiveMode && library.isRankingLoading(for: period, date: selectedDate)
    }

    private var currentError: String? {
        library.isLiveMode ? library.rankingError(for: period, date: selectedDate) : nil
    }

    private var currentPagingError: String? {
        library.isLiveMode ? library.rankingPagingError(for: period, date: selectedDate) : nil
    }

    private var formattedDateLabel: String? {
        RankingQueryKey.format(date: selectedDate)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 15) {
                Chips(labels: availablePeriods.map(\.rawValue), selected: period.rawValue) {
                    period = RankingPeriod(rawValue: $0) ?? .day
                }

                HStack(spacing: 8) {
                    Text(period.isR18 ? "插画 · R-18" : "插画")
                        .font(.title3.bold())

                    if let formattedDateLabel {
                        Button {
                            selectedDate = nil
                        } label: {
                            Label(formattedDateLabel, systemImage: "xmark.circle.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .shizukuGlassCapsule(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("rankingActiveDateBadge")
                    }

                    Spacer()

                    if library.isLiveMode {
                        Text(selectedDate == nil ? "Pixiv 实时榜单" : "历史榜单")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("示例榜单 · 去登录", action: onOpenAccount)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)

                if isLoading && works.isEmpty {
                    RankingHeroSkeleton(usesPodiumLayout: usesPodiumLayout, paneWidth: paneWidth)
                    ArtworkGridSkeleton(columns: 2)
                } else if let currentError, works.isEmpty {
                    ContentUnavailableView {
                        Label("排行榜加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(currentError)
                    } actions: {
                        Button("重试") {
                            Task { await library.loadRanking(period, date: selectedDate, force: true) }
                        }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("rankingRetryButton")
                    }
                    .padding(.vertical, 48)
                } else if let winner = works.first {
                    FeedRefreshBanner(
                        isRefreshing: isLoading,
                        errorMessage: currentError
                    ) {
                        Task { await library.loadRanking(period, date: selectedDate, force: true) }
                    }

                    if usesPodiumLayout && works.count >= 3 {
                        rankingPodium(first: winner, second: works[1], third: works[2])
                            .padding(.horizontal, paneWidth >= 1080 ? 24 : 22)

                        ArtworkGrid(
                            works: Array(works.dropFirst(3)),
                            columns: 2,
                            firstRank: 4,
                            isLoadingMore: library.isRankingPaging(for: period, date: selectedDate),
                            pagingError: currentPagingError,
                            onLoadMore: library.isLiveMode ? {
                                Task { await library.loadMoreRanking(period, date: selectedDate) }
                            } : nil
                        )
                    } else {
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
                        .contentShape(.contextMenuPreview, .rect(cornerRadius: 19))
                        .artworkImageContextMenu(work: winner)
                        .accessibilityIdentifier("winner-\(winner.id)")

                        ArtworkGrid(
                            works: Array(works.dropFirst()),
                            columns: 2,
                            firstRank: 2,
                            isLoadingMore: library.isRankingPaging(for: period, date: selectedDate),
                            pagingError: currentPagingError,
                            onLoadMore: library.isLiveMode ? {
                                Task { await library.loadMoreRanking(period, date: selectedDate) }
                            } : nil
                        )
                    }
                } else {
                    ContentUnavailableView("暂无榜单数据", systemImage: "trophy")
                        .padding(.vertical, 64)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                let quantized = floor(newWidth)
                if quantized > 1, abs(quantized - paneWidth) >= 1 {
                    paneWidth = quantized
                }
            }
        }
        .refreshable {
            if library.isLiveMode {
                await library.loadRanking(period, date: selectedDate, force: true)
            }
        }
        .task(id: "\(library.isLiveMode)-\(period.rawValue)-\(formattedDateLabel ?? "latest")") {
            if library.isLiveMode {
                await library.loadRanking(period, date: selectedDate)
            }
        }
        .onChange(of: showR18Modes) { _, enabled in
            if !enabled && period.isR18 {
                period = .day
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showDateSheet = true
                } label: {
                    Label(
                        selectedDate == nil ? "历史日期" : "已选历史日期",
                        systemImage: selectedDate == nil ? "calendar" : "calendar.badge.clock"
                    )
                }
                .accessibilityIdentifier("rankingDateButton")
                .popover(
                    isPresented: Binding(
                        get: { horizontalSizeClass == .regular && showDateSheet },
                        set: { if !$0 { showDateSheet = false } }
                    )
                ) {
                    RankingDatePickerSheet(selectedDate: $selectedDate)
                        .frame(width: 360, height: 420)
                }

                Menu {
                    Toggle("显示 R-18 榜单", isOn: $showR18Modes)
                        .accessibilityIdentifier("rankingR18Toggle")
                    if selectedDate != nil {
                        Button("回到最新榜单", systemImage: "arrow.uturn.backward") {
                            selectedDate = nil
                        }
                    }
                } label: {
                    Label("榜单选项", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("rankingOptionsMenu")
            }
        }
        .sheet(
            isPresented: Binding(
                get: { horizontalSizeClass != .regular && showDateSheet },
                set: { if !$0 { showDateSheet = false } }
            )
        ) {
            RankingDatePickerSheet(selectedDate: $selectedDate)
                .presentationDetents([.medium, .large])
        }
        .navigationTitle("排行榜")
        .background(.canvas)
    }

    private func rankingPodium(first: Artwork, second: Artwork, third: Artwork) -> some View {
        HStack(spacing: 12) {
            podiumTile(work: first, rank: 1, height: 292, isPrimary: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("winner-\(first.id)")

            VStack(spacing: 12) {
                podiumTile(work: second, rank: 2, height: 140, isPrimary: false)
                    .accessibilityIdentifier("work-\(second.id)")
                podiumTile(work: third, rank: 3, height: 140, isPrimary: false)
                    .accessibilityIdentifier("work-\(third.id)")
            }
            .frame(width: min(380, max(240, paneWidth * 0.36)))
        }
    }

    private func podiumTile(work: Artwork, rank: Int, height: CGFloat, isPrimary: Bool) -> some View {
        NavigationLink(value: work) {
            ZStack(alignment: .bottomLeading) {
                CroppedImage(media: work.media)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.68)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(work.title)
                        .font(isPrimary ? .title2.bold() : .headline)
                        .lineLimit(1)
                    Text(work.artist)
                        .font(isPrimary ? .subheadline : .caption)
                        .opacity(0.9)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(isPrimary ? 16 : 12)
            }
            .frame(height: height)
            .clipShape(.rect(cornerRadius: isPrimary ? 15 : 13))
            .overlay(alignment: .topLeading) {
                RankBadge(rank: rank).padding(isPrimary ? 12 : 8)
            }
            .overlay(alignment: .topTrailing) {
                if work.pageCount > 1 {
                    Text("\(work.pageCount)P")
                        .font(.caption2.bold()).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: .capsule)
                        .padding(isPrimary ? 12 : 8)
                }
            }
            .padding(4)
            .background(.thinMaterial, in: .rect(cornerRadius: isPrimary ? 19 : 17))
            .overlay {
                RoundedRectangle(cornerRadius: isPrimary ? 19 : 17)
                    .strokeBorder(.quaternary, lineWidth: 0.6)
            }
            .contentShape(.rect(cornerRadius: isPrimary ? 19 : 17))
        }
        .id(work.id)
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: isPrimary ? 19 : 17))
        .artworkImageContextMenu(work: work)
    }
}

private struct RankingDatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedDate: Date?
    @State private var draftDate: Date

    private static var latestSelectableDate: Date {
        Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
    }

    init(selectedDate: Binding<Date?>) {
        _selectedDate = selectedDate
        _draftDate = State(initialValue: selectedDate.wrappedValue ?? Self.latestSelectableDate)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                DatePicker(
                    "选择榜单日期",
                    selection: $draftDate,
                    in: ...Self.latestSelectableDate,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .padding(.horizontal)

                if selectedDate != nil {
                    Button("恢复查看最新榜单", role: .destructive) {
                        selectedDate = nil
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .navigationTitle("历史排行榜日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("确定") {
                        selectedDate = draftDate
                        dismiss()
                    }
                    .bold()
                    .accessibilityIdentifier("confirmRankingDateButton")
                }
            }
        }
    }
}
