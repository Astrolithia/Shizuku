import SwiftUI

struct RankingView: View {
    @Environment(Library.self) private var library
    @State private var period = RankingPeriod.day

    var body: some View {
        let works = library.catalog.ranking(for: period)
        ScrollView {
            VStack(spacing: 15) {
                Chips(labels: RankingPeriod.allCases.map(\.rawValue), selected: period.rawValue) {
                    period = RankingPeriod(rawValue: $0) ?? .day
                }
                HStack {
                    Text("插画").font(.title3.bold())
                    Spacer()
                    Text("示例榜单").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal, 18)
                if let winner = works.first {
                    NavigationLink(value: winner) {
                        Color.clear.aspectRatio(1.8, contentMode: .fit)
                            .overlay { CroppedImage(name: winner.image) }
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
                    .accessibilityIdentifier("winner-\(winner.id)")
                    ArtworkGrid(works: Array(works.dropFirst()), columns: 2, firstRank: 2)
                }
            }
        }
        .navigationTitle("排行榜").background(.canvas)
    }
}
