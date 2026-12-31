import SwiftUI

struct SearchFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var options: PixivSearchOptions

    @State private var draft: PixivSearchOptions

    init(options: Binding<PixivSearchOptions>) {
        _options = options
        _draft = State(initialValue: options.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("匹配与排序") {
                    Picker("匹配目标", selection: $draft.target) {
                        ForEach(PixivSearchTarget.allCases) { target in
                            Text(target.title).tag(target)
                        }
                    }
                    .accessibilityIdentifier("searchTargetPicker")

                    Picker("排序方式", selection: $draft.sort) {
                        ForEach(PixivSearchSort.allCases) { sort in
                            Text(sort.requiresPremium ? "\(sort.title)（会员）" : sort.title).tag(sort)
                        }
                    }
                    .accessibilityIdentifier("searchSortPicker")
                }

                Section("内容与门槛筛选") {
                    Picker("AI 作品", selection: $draft.aiFilter) {
                        ForEach(PixivSearchAIFilter.allCases) { filter in
                            Text(filter.title).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("searchAIFilterPicker")

                    Picker("作品类型", selection: $draft.mediaFilter) {
                        ForEach(PixivSearchMediaFilter.allCases) { media in
                            Text(media.title).tag(media)
                        }
                    }

                    Picker("收藏门槛", selection: $draft.bookmarkThreshold) {
                        ForEach(PixivBookmarkThreshold.allCases) { threshold in
                            Text(threshold.title).tag(threshold)
                        }
                    }
                }

                Section {
                    Toggle("按投稿日期范围筛选", isOn: $draft.usesDateRange)
                        .accessibilityIdentifier("searchDateRangeToggle")

                    if draft.usesDateRange {
                        DatePicker(
                            "开始日期",
                            selection: $draft.startDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        DatePicker(
                            "结束日期",
                            selection: $draft.endDate,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                    }
                } header: {
                    Text("时间范围")
                } footer: {
                    Text("日期按东京时区格式化为 YYYY-MM-DD 传给 Pixiv 搜索接口。")
                }

                Section("热门预览") {
                    Toggle("在结果顶部显示热门预览", isOn: $draft.showPopularPreview)
                        .accessibilityIdentifier("searchPopularPreviewToggle")
                }

                if !draft.isDefault {
                    Section {
                        Button("重置全部筛选", role: .destructive) {
                            draft = PixivSearchOptions()
                        }
                        .accessibilityIdentifier("resetSearchFiltersButton")
                    }
                }
            }
            .navigationTitle("搜索筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("应用") {
                        options = draft
                        dismiss()
                    }
                    .bold()
                    .accessibilityIdentifier("applySearchFiltersButton")
                }
            }
        }
    }
}
