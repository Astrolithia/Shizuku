struct SampleCatalog: ArtworkCatalog {
    let works: [Artwork] = [
        .init(id: 101, image: "midsummer", title: "夏の彼方", artist: "青井", date: "7 月 27 日", tags: ["夏天", "蓝天", "海边"]),
        .init(id: 102, image: "ember", title: "夕暮れの街", artist: "日和", date: "7 月 26 日", tags: ["黄昏", "街道"]),
        .init(id: 103, image: "azur", title: "Blue hour", artist: "nagi", date: "7 月 25 日", tags: ["星空", "海边"]),
        .init(id: 104, image: "bloom", title: "桜の便り", artist: "花音", date: "7 月 24 日", tags: ["樱花", "蓝天"]),
        .init(id: 105, image: "gold", title: "风吹过花田", artist: "小野", date: "7 月 23 日", tags: ["花田", "夏天"]),
        .init(id: 106, image: "night", title: "星降る夜", artist: "nagi", date: "7 月 22 日", tags: ["星空", "海边"]),
        .init(id: 107, image: "frost", title: "薄明", artist: "日和", date: "7 月 21 日", tags: ["街道", "蓝天"]),
        .init(id: 108, image: "shore", title: "沿岸線", artist: "青井", date: "7 月 20 日", tags: ["海边", "黄昏"]),
        .init(id: 109, image: "tide", title: "夏の庭", artist: "小野", date: "7 月 19 日", tags: ["花田", "蓝天", "夏天"]),
        .init(id: 110, image: "afterglow", title: "灯火", artist: "日和", date: "7 月 18 日", tags: ["街道", "黄昏"]),
        .init(id: 111, image: "mist", title: "春霞", artist: "花音", date: "7 月 17 日", tags: ["樱花", "花田"]),
        .init(id: 112, image: "daybreak", title: "黎明", artist: "青井", date: "7 月 16 日", tags: ["海边", "蓝天"])
    ]

    func ranking(for period: RankingPeriod) -> [Artwork] {
        let ids = switch period {
        case .day: [110, 101, 106, 105, 102, 104, 108, 112, 103, 107, 109, 111]
        case .week: [106, 104, 109, 111, 110, 105, 102, 103, 101, 107, 108, 112]
        case .month: [108, 102, 106, 107, 105, 104, 101, 110, 112, 111, 103, 109]
        case .newArtists: [104, 105, 109, 111]
        case .original: [103, 107, 109, 110, 101, 104, 108, 102, 111]
        }
        let byID = Dictionary(uniqueKeysWithValues: works.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }
}
