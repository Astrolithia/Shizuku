import SwiftUI

struct CollectionView: View {
    @Environment(Library.self) private var library
    let isActivity: Bool
    let discover: () -> Void

    var body: some View {
        let works = library.catalog.works.filter {
            isActivity ? library.following.contains($0.artist) : library.bookmarks.contains($0.id)
        }
        ScrollView {
            if !works.isEmpty { ArtworkGrid(works: works) }
        }
        .overlay {
            if works.isEmpty {
                ContentUnavailableView {
                    Label(isActivity ? "尚未关注画师" : "还没有收藏", systemImage: isActivity ? "person.2" : "heart")
                } description: {
                    Text(isActivity ? "在作品详情中关注画师，就能在这里看到他们的作品。" : "轻点作品上的爱心，将它保存在本机。")
                } actions: {
                    Button("去发现", action: discover).buttonStyle(.glass)
                }
            }
        }
        .navigationTitle(isActivity ? "动态" : "收藏").background(.canvas)
    }
}
