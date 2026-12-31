import SwiftUI

struct BrowsingHistoryView: View {
    @Environment(LocalRecordsStore.self) private var records
    @State private var query = ""

    private var filtered: [BrowsingHistoryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return records.history }
        return records.history.filter { entry in
            entry.title.localizedStandardContains(trimmed)
                || entry.artist.localizedStandardContains(trimmed)
                || String(entry.artworkID).contains(trimmed)
                || entry.tags.contains { $0.localizedStandardContains(trimmed) }
        }
    }

    var body: some View {
        Group {
            if records.history.isEmpty {
                ContentUnavailableView(
                    "暂无浏览历史",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("打开任意作品详情页后，会自动记录在这里方便回看。")
                )
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    ForEach(filtered) { entry in
                        NavigationLink(value: entry.toArtwork()) {
                            HStack(spacing: 12) {
                                CroppedImage(media: entry.media)
                                    .frame(width: 56, height: 72)
                                    .clipShape(.rect(cornerRadius: 9))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title)
                                        .font(.headline)
                                        .lineLimit(1)

                                    Text(entry.artist)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)

                                    Text("ID \(entry.artworkID) · \(entry.visitedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .accessibilityIdentifier("historyEntry-\(entry.artworkID)")
                    }
                    .onDelete { offsets in
                        for idx in offsets where filtered.indices.contains(idx) {
                            records.removeHistory(artworkID: filtered[idx].artworkID)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("浏览历史")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "筛选历史作品、画师或 ID")
        .toolbar {
            if !records.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空", role: .destructive) {
                        records.clearHistory()
                    }
                    .accessibilityIdentifier("clearHistoryButton")
                }
            }
        }
    }
}
