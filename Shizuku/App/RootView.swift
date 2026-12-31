import SwiftUI

private enum SectionTab: Hashable {
    case discover, ranking, activity, bookmarks, search
}

struct RootView: View {
    @State private var tab = SectionTab.discover

    var body: some View {
        TabView(selection: $tab) {
            Tab("发现", systemImage: "square.grid.2x2.fill", value: .discover) {
                ArtworkStack { DiscoverView() }
            }
            Tab("排行", systemImage: "trophy.fill", value: .ranking) {
                ArtworkStack { RankingView() }
            }
            Tab("动态", systemImage: "person.2.fill", value: .activity) {
                ArtworkStack { CollectionView(isActivity: true) { tab = .discover } }
            }
            Tab("收藏", systemImage: "heart.fill", value: .bookmarks) {
                ArtworkStack { CollectionView(isActivity: false) { tab = .discover } }
            }
            Tab(value: .search, role: .search) {
                ArtworkStack { SearchView() }
            }
        }
    }
}

private struct ArtworkStack<Root: View>: View {
    @ViewBuilder let root: () -> Root

    var body: some View {
        NavigationStack {
            root()
                .navigationDestination(for: Artwork.self) { ArtworkDetail(work: $0) }
                .navigationDestination(for: String.self) { term in
                    ResultsView(term: term)
                }
        }
    }
}
