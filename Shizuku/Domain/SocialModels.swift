import Foundation

enum PixivVisibility: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case `public`
    case `private`

    var id: String { rawValue }

    var title: String {
        switch self {
        case .public: "公开"
        case .private: "非公开"
        }
    }
}

enum FollowingFeedScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case `public`
    case `private`

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "全部"
        case .public: "公开关注"
        case .private: "非公开关注"
        }
    }
}

enum ArtistWorkType: String, CaseIterable, Identifiable, Hashable, Sendable {
    case illust
    case manga

    var id: String { rawValue }

    var title: String {
        switch self {
        case .illust: "插画"
        case .manga: "漫画"
        }
    }
}

enum UserConnectionKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case following
    case followers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .following: "关注"
        case .followers: "粉丝"
        }
    }

    var emptyTitle: String {
        switch self {
        case .following: "暂无关注画师"
        case .followers: "暂无粉丝"
        }
    }
}

struct ArtistRoute: Hashable, Sendable {
    let id: Int?
    let name: String
    let avatar: ArtworkMedia?

    init(id: Int?, name: String, avatar: ArtworkMedia? = nil) {
        self.id = id
        self.name = name
        self.avatar = avatar
    }

    init(work: Artwork) {
        self.id = work.artistID
        self.name = work.artist
        self.avatar = work.avatar
    }
}

struct UserConnectionRoute: Hashable, Sendable {
    let userID: Int?
    let artistName: String
    let initialKind: UserConnectionKind
}

struct ArtistProfile: Hashable, Sendable {
    let id: Int?
    let name: String
    let account: String
    let avatar: ArtworkMedia?
    let background: ArtworkMedia?
    let bio: String
    let region: String?
    let job: String?
    let webpage: URL?
    let twitterAccount: String?
    let twitterURL: URL?
    let totalIllusts: Int
    let totalManga: Int
    let totalNovels: Int
    let totalFollowUsers: Int
    let totalPublicBookmarks: Int
    let isFollowed: Bool
    let followVisibility: PixivVisibility
}

struct UserPreviewItem: Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let account: String
    let avatar: ArtworkMedia?
    let isFollowed: Bool
    let works: [Artwork]

    var route: ArtistRoute {
        ArtistRoute(id: id > 0 ? id : nil, name: name, avatar: avatar)
    }
}

struct UserPreviewPage: Hashable, Sendable {
    let users: [UserPreviewItem]
    let nextURL: URL?

    static let empty = UserPreviewPage(users: [], nextURL: nil)
}

struct ArtworkComment: Identifiable, Hashable, Sendable {
    let id: Int
    let text: String
    let date: String
    let userID: Int?
    let userName: String
    let userAccount: String
    let userAvatar: ArtworkMedia?
    let hasReplies: Bool
    let parentCommentText: String?
    let parentUserName: String?
    let stampURL: URL?

    var authorRoute: ArtistRoute {
        ArtistRoute(id: userID, name: userName, avatar: userAvatar)
    }
}

struct CommentPage: Hashable, Sendable {
    let totalComments: Int
    let comments: [ArtworkComment]
    let nextURL: URL?

    static let empty = CommentPage(totalComments: 0, comments: [], nextURL: nil)
}

struct BookmarkTagOption: Identifiable, Hashable, Sendable {
    let name: String
    var isRegistered: Bool

    var id: String { name }
}

struct BookmarkDetailInfo: Hashable, Sendable {
    let isBookmarked: Bool
    let visibility: PixivVisibility
    let tags: [BookmarkTagOption]
}

struct BookmarkTagCount: Identifiable, Hashable, Sendable {
    let name: String
    let count: Int

    var id: String { name }
}

struct BookmarkTagPage: Hashable, Sendable {
    let tags: [BookmarkTagCount]
    let nextURL: URL?

    static let empty = BookmarkTagPage(tags: [], nextURL: nil)
}

struct FollowDetailInfo: Hashable, Sendable {
    let isFollowed: Bool
    let visibility: PixivVisibility
}

struct OfflineBookmarkRecord: Codable, Hashable, Sendable {
    var visibility: PixivVisibility
    var tags: [String]
}
