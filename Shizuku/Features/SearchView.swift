import SwiftUI

struct SearchView: View {
    @Environment(Library.self) private var library
    @State private var query = ""
    private let topics = ["夏天", "樱花", "黄昏", "蓝天", "海边", "星空"]

    private var artists: [Artwork] {
        var names: Set<String> = []
        return library.catalog.works.filter { names.insert($0.artist).inserted }
    }

    var body: some View {
        ScrollView {
            if query.isEmpty {
                VStack(alignment: .leading, spacing: 15) {
                    if !library.recent.isEmpty {
                        HStack {
                            Text("最近搜索").font(.title3.bold())
                            Spacer()
                            Button("清除") { library.clearRecent() }.font(.subheadline)
                        }.padding(.horizontal, 18)
                        Chips(labels: library.recent, selected: nil, action: select)
                    }
                    Text("热门标签").font(.title3.bold()).padding(.horizontal, 18)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                        ForEach(topics, id: \.self) { tag in
                            if let work = library.catalog.works.last(where: { $0.tags.contains(tag) }) {
                                Button { select(tag) } label: {
                                    Color.clear.aspectRatio(2.2, contentMode: .fit)
                                        .overlay { CroppedImage(name: work.image) }
                                        .overlay { LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .top, endPoint: .bottom) }
                                        .overlay(alignment: .bottomLeading) {
                                            Text("#\(tag)").font(.headline).foregroundStyle(.white).padding(10)
                                        }
                                        .clipShape(.rect(cornerRadius: 13))
                                        .contentShape(.rect(cornerRadius: 13))
                                }
                                .buttonStyle(.plain).accessibilityIdentifier("tag-\(tag)")
                            }
                        }
                    }.padding(.horizontal, 18)
                    Text("推荐画师").font(.title3.bold()).padding(.horizontal, 18).padding(.top)
                    ScrollView(.horizontal) {
                        HStack(spacing: 18) {
                            ForEach(artists) { artist in
                                Button { select(artist.artist) } label: {
                                    VStack {
                                        Avatar(work: artist, size: 56)
                                        Text(artist.artist).font(.caption.bold())
                                    }
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 18)
                    }.scrollIndicators(.hidden)
                }
            } else {
                SearchGrid(term: query)
            }
        }
        .background(.canvas).navigationTitle("搜索")
        .searchable(text: $query, prompt: "作品、画师、标签或 ID")
        .onSubmit(of: .search) { library.remember(query) }
    }

    private func select(_ term: String) {
        query = term
        library.remember(term)
    }
}

struct ResultsView: View {
    let term: String
    var body: some View {
        ScrollView { SearchGrid(term: term) }.navigationTitle(term).background(.canvas)
    }
}

private struct SearchGrid: View {
    @Environment(Library.self) private var library
    let term: String
    var body: some View {
        let works = library.catalog.works.filter { $0.matches(term) }
        if works.isEmpty { ContentUnavailableView.search(text: term) }
        else { ArtworkGrid(works: works) }
    }
}
