import SwiftUI

extension ShapeStyle where Self == Color {
    static var canvas: Color { Color(uiColor: .systemGroupedBackground) }
}

struct BookmarkButton: View {
    @Environment(Library.self) private var library
    let work: Artwork

    var body: some View {
        let saved = library.bookmarks.contains(work.id)
        Button(saved ? "取消收藏" : "收藏作品", systemImage: saved ? "heart.fill" : "heart") {
            library.toggleBookmark(work)
        }
        .labelStyle(.iconOnly)
        .font(.title3.bold())
        .foregroundStyle(saved ? Color.pink : Color.primary)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityIdentifier("bookmark")
    }
}

struct Chips: View {
    let labels: [String]
    let selected: String?
    let action: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                ForEach(labels, id: \.self) { label in
                    let active = label == selected
                    Button { action(label) } label: {
                        Text(label).font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .foregroundStyle(active ? Color.canvas : Color.primary)
                            .background {
                                if active { Capsule().fill(.primary) }
                                else { Capsule().fill(.thinMaterial).stroke(.quaternary) }
                            }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(.horizontal, 18)
        }
        .scrollIndicators(.hidden)
    }
}

struct CroppedImage: View {
    let name: String

    var body: some View {
        GeometryReader { proxy in
            Image(decorative: name)
                .resizable()
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
    }
}

struct Avatar: View {
    let work: Artwork
    var size: CGFloat = 28

    var body: some View {
        Image(decorative: work.image).resizable().scaledToFill()
            .frame(width: size, height: size).clipped().clipShape(.circle)
            .accessibilityHidden(true)
    }
}

struct GridHeading: View {
    let title: String
    @Binding var columns: Int

    var body: some View {
        HStack {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            Button("切换列数", systemImage: columns == 3 ? "square.grid.3x3" : "square.grid.2x2") {
                columns = columns == 3 ? 2 : 3
            }
            .labelStyle(.iconOnly).foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
        }
        .padding(.leading, 18).padding(.trailing, 6)
    }
}
