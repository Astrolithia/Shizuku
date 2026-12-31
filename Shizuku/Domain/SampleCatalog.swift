struct SampleCatalog: ArtworkCatalog {
    let works: [Artwork] = [
        .init(
            id: 101,
            image: "midsummer",
            extraImages: ["shore", "daybreak"],
            title: "夏の彼方",
            caption: "盛夏海边的三幅练习。<br />包含清晨与海岸线差分，欢迎滑动浏览多页原图。<br /><strong>离线示例作品</strong>",
            artist: "青井",
            date: "7 月 27 日",
            tags: ["夏天", "蓝天", "海边"],
            width: 1440,
            height: 1920,
            totalViews: 18420,
            totalBookmarks: 2640,
            series: ArtworkSeries(id: 7001, title: "盛夏海岸物语")
        ),
        .init(
            id: 102,
            image: "ember",
            title: "夕暮れの街",
            caption: "放学后的橘红色街道与电线剪影。",
            artist: "日和",
            date: "7 月 26 日",
            tags: ["黄昏", "街道"],
            width: 1200,
            height: 1600,
            totalViews: 9320,
            totalBookmarks: 1280
        ),
        .init(
            id: 103,
            image: "azur",
            extraImages: ["night"],
            title: "Blue hour",
            caption: "日落之后到入夜之前的蓝色时刻，天际线与海面之间短暂出现深钴蓝与暖橘色交织的渐变。<br />本次练习重点记录了海风吹过堤岸时的反光层次、远景云层的冷暖过渡以及海岸灯塔初亮时的氛围变化。<br />更多同类光影速写与完整设定整理在 <a href=\"https://www.pixiv.net/\">Pixiv 作品集主页</a>，欢迎留言交流构图与配色想法。",
            artist: "nagi",
            date: "7 月 25 日",
            tags: ["星空", "海边"],
            width: 1500,
            height: 1000,
            totalViews: 14110,
            totalBookmarks: 1980
        ),
        .init(id: 104, image: "bloom", title: "桜の便り", artist: "花音", date: "7 月 24 日", tags: ["樱花", "蓝天"]),
        .init(id: 105, image: "gold", title: "风吹过花田", artist: "小野", date: "7 月 23 日", tags: ["花田", "夏天"]),
        .init(id: 106, image: "night", title: "星降る夜", artist: "nagi", date: "7 月 22 日", tags: ["星空", "海边"]),
        .init(id: 107, image: "frost", title: "薄明", artist: "日和", date: "7 月 21 日", tags: ["街道", "蓝天"], width: 1600, height: 1000),
        .init(id: 108, image: "shore", title: "沿岸線", artist: "青井", date: "7 月 20 日", tags: ["海边", "黄昏"]),
        .init(id: 109, image: "tide", title: "夏の庭", artist: "小野", date: "7 月 19 日", tags: ["花田", "蓝天", "夏天"], width: 1200, height: 1200),
        .init(id: 110, image: "afterglow", title: "灯火", artist: "日和", date: "7 月 18 日", tags: ["街道", "黄昏"]),
        .init(id: 111, image: "mist", title: "春霞", artist: "花音", date: "7 月 17 日", tags: ["樱花", "花田"]),
        .init(id: 112, image: "daybreak", title: "黎明", artist: "青井", date: "7 月 16 日", tags: ["海边", "蓝天"])
    ]

    func ranking(for period: RankingPeriod) -> [Artwork] {
        let ids = switch period {
        case .day, .dayR18: [110, 101, 106, 105, 102, 104, 108, 112, 103, 107, 109, 111]
        case .week, .weekR18: [106, 104, 109, 111, 110, 105, 102, 103, 101, 107, 108, 112]
        case .month: [108, 102, 106, 107, 105, 104, 101, 110, 112, 111, 103, 109]
        case .dayMale, .dayMaleR18: [101, 106, 103, 110, 108, 102, 112, 107]
        case .dayFemale, .dayFemaleR18: [104, 109, 111, 105, 101, 103, 106, 108]
        case .newArtists: [104, 105, 109, 111]
        case .original: [103, 107, 109, 110, 101, 104, 108, 102, 111]
        case .dayAI, .dayR18AI: [103, 106, 110, 101, 104, 108]
        }
        let byID = Dictionary(uniqueKeysWithValues: works.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }
}
