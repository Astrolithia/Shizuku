import SwiftUI

struct ArtworkDetail: View {
    @Environment(Library.self) private var library
    let work: Artwork
    @State private var expanded = false
    @State private var related: [Artwork] = []
    @State private var loadingRelated = false

    var body: some View {
        ScrollView {
            VStack(spacing: -26) {
                Button { expanded = true } label: {
                    FullArtworkImage(media: work.media)
                }
                .buttonStyle(.plain).accessibilityLabel("全屏查看作品")
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(work.title).font(.title.bold())
                            Text(metadataText).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        BookmarkButton(work: work)
                    }
                    ArtistRow(work: work)
                    Divider()
                    ScrollView(.horizontal) {
                        HStack(spacing: 22) {
                            ForEach(work.tags, id: \.self) { tag in
                                NavigationLink("#\(tag)", value: tag).font(.subheadline.bold())
                            }
                        }.frame(minHeight: 44)
                    }.scrollIndicators(.hidden)
                    Text("相关作品").font(.title3.bold())
                }
                .padding(20).background(.regularMaterial, in: .rect(cornerRadius: 26))
                .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.quaternary) }
            }

            if loadingRelated && related.isEmpty {
                ProgressView()
                    .padding(.vertical, 32)
            } else if !related.isEmpty {
                ArtworkGrid(works: related)
            }
        }
        .task(id: "\(library.isLiveMode)-\(work.id)") {
            loadingRelated = true
            related = await library.relatedWorks(for: work)
            loadingRelated = false
        }
        .background(.canvas).ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            Button("全屏", systemImage: "arrow.up.left.and.arrow.down.right") { expanded = true }
        }
        .fullScreenCover(isPresented: $expanded) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                FullArtworkImage(media: work.media)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Button("关闭", systemImage: "xmark") { expanded = false }
                    .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                    .controlSize(.large).padding()
            }.preferredColorScheme(.dark)
        }
    }

    private var metadataText: String {
        var parts: [String] = []
        if !work.date.isEmpty { parts.append(work.date) }
        parts.append(library.isLiveMode ? "ID \(work.id)" : "示例 ID \(work.id)")
        if work.totalBookmarks > 0 {
            parts.append("\(work.totalBookmarks) 收藏")
        }
        return parts.joined(separator: "  ·  ")
    }
}

private struct ArtistRow: View {
    @Environment(Library.self) private var library
    let work: Artwork

    var body: some View {
        let following = library.isFollowing(work)
        HStack {
            NavigationLink(value: work.artist) {
                HStack {
                    Avatar(work: work, size: 44)
                    Text(work.artist).font(.headline)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
            Spacer()
            Button { library.toggleFollowing(work) } label: {
                Label(following ? "已关注" : "关注", systemImage: following ? "checkmark" : "plus")
                    .font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 10)
                    .foregroundStyle(.canvas).background(.primary, in: .capsule)
            }
            .buttonStyle(.plain).accessibilityIdentifier("follow")
        }
    }
}
