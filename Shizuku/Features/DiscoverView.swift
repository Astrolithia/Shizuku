import SwiftUI

struct DiscoverView: View {
    @Environment(Library.self) private var library
    @State private var selected = "推荐"
    @State private var index = 0
    @AppStorage("grid.columns") private var columns = 3
    private let categories = ["推荐", "插画", "漫画", "小说", "特辑", "新作"]

    private var entries: [Artwork] {
        let works = library.catalog.works
        switch selected {
        case "推荐": return works.filter { $0.id != works[index].id }
        case "漫画", "小说": return []
        case "特辑": return works.filter { $0.tags.contains("海边") }
        case "插画": return works.sorted { $0.artist < $1.artist }
        default: return works
        }
    }

    var body: some View {
        let works = library.catalog.works
        ScrollView {
            if works.indices.contains(index) {
                VStack(spacing: 0) {
                    FeaturedArtwork(works: works, index: $index)
                    Chips(labels: categories, selected: selected) { selected = $0 }
                        .padding(.vertical, 12)
                    if entries.isEmpty {
                        ContentUnavailableView("暂无\(selected)示例", systemImage: "books.vertical",
                                               description: Text("当前为离线预览，仅提供插画。"))
                    } else {
                        GridHeading(title: selected == "推荐" ? "为你推荐" : selected == "特辑" ? "海边特辑" : selected,
                                    columns: $columns)
                        ArtworkGrid(works: entries, columns: columns)
                    }
                    Text("离线示例 · 未连接 Pixiv").font(.footnote).foregroundStyle(.secondary).padding()
                }
            } else {
                ContentUnavailableView("暂无作品", systemImage: "photo").padding(.top, 130)
            }
        }
        .background(.canvas)
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct FeaturedArtwork: View {
    let works: [Artwork]
    @Binding var index: Int
    @State private var showInfo = false

    var body: some View {
        let work = works[index]
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                HStack(spacing: 0) {
                    Button {
                        index = (index + 1) % works.count
                    } label: {
                        Label("下一幅", systemImage: "arrow.clockwise")
                            .frame(width: 46, height: 44).contentShape(.rect)
                    }
                    Button { showInfo = true } label: {
                        Label("关于 Shizuku", systemImage: "info.circle")
                            .frame(width: 46, height: 44).contentShape(.rect)
                    }
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3)
                .padding(.horizontal, 4).glassEffect()
            }
            Spacer(minLength: 46)
            HStack(alignment: .bottom) {
                Label("今日推荐 · 插画", systemImage: "circle.fill")
                    .font(.footnote.weight(.medium)).labelStyle(SpotLabel())
                Spacer()
                HStack(spacing: 0) {
                    ForEach(works.indices.prefix(3), id: \.self) { i in
                        Button { index = i } label: {
                            Image(decorative: works[i].image).resizable().scaledToFill()
                                .frame(width: 29, height: 39).clipped().clipShape(.rect(cornerRadius: 6))
                                .padding(2).overlay {
                                    RoundedRectangle(cornerRadius: 8).stroke(.primary, lineWidth: i == index ? 2 : 0)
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
                Text("·  \(work.date)").foregroundStyle(.secondary)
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
            GeometryReader { proxy in
                Image(decorative: work.image).resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    .overlay {
                        LinearGradient(stops: [.init(color: .clear, location: 0.32),
                                               .init(color: Color.canvas.opacity(0.83), location: 0.62),
                                               .init(color: .canvas, location: 0.87)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .sheet(isPresented: $showInfo) {
            ContentUnavailableView("Shizuku · 雫", systemImage: "drop.fill",
                                   description: Text("非官方 Pixiv 客户端 · 离线预览\n作品、画师和排名均为示例。收藏、关注和搜索记录仅保存在此设备。"))
                .presentationDetents([.medium]).presentationDragIndicator(.visible)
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
