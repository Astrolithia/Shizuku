import Foundation

struct PixivUserDetailResponseDTO: Decodable, Sendable {
    let user: PixivUserDetailUserDTO
    let profile: PixivUserDetailProfileDTO

    func toArtistProfile(followVisibility: PixivVisibility = .public) -> ArtistProfile {
        let avatar = user.profileImageURLs.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
        let background = profile.backgroundImageURL.map { ArtworkMedia.remote(preview: $0, full: $0) }
        return ArtistProfile(
            id: user.id,
            name: user.name,
            account: user.account,
            avatar: avatar,
            background: background,
            bio: user.comment ?? "",
            region: nonEmpty(profile.region),
            job: nonEmpty(profile.job),
            webpage: profile.webpage,
            twitterAccount: nonEmpty(profile.twitterAccount),
            twitterURL: profile.twitterURL,
            totalIllusts: profile.totalIllusts,
            totalManga: profile.totalManga,
            totalNovels: profile.totalNovels,
            totalFollowUsers: profile.totalFollowUsers,
            totalPublicBookmarks: profile.totalPublicBookmarks,
            isFollowed: user.isFollowed ?? false,
            followVisibility: followVisibility
        )
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

struct PixivUserDetailUserDTO: Decodable, Sendable {
    let id: Int
    let name: String
    let account: String
    let profileImageURLs: PixivProfileImageURLsDTO
    let comment: String?
    let isFollowed: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case account
        case profileImageURLs = "profile_image_urls"
        case comment
        case isFollowed = "is_followed"
    }
}

struct PixivUserDetailProfileDTO: Decodable, Sendable {
    let webpage: URL?
    let region: String?
    let job: String?
    let totalFollowUsers: Int
    let totalIllusts: Int
    let totalManga: Int
    let totalNovels: Int
    let totalPublicBookmarks: Int
    let backgroundImageURL: URL?
    let twitterAccount: String?
    let twitterURL: URL?

    enum CodingKeys: String, CodingKey {
        case webpage
        case region
        case job
        case totalFollowUsers = "total_follow_users"
        case totalIllusts = "total_illusts"
        case totalManga = "total_manga"
        case totalNovels = "total_novels"
        case totalPublicBookmarks = "total_illust_bookmarks_public"
        case backgroundImageURL = "background_image_url"
        case twitterAccount = "twitter_account"
        case twitterURL = "twitter_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        webpage = Self.decodeURL(container, forKey: .webpage)
        region = try container.decodeIfPresent(String.self, forKey: .region)
        job = try container.decodeIfPresent(String.self, forKey: .job)
        totalFollowUsers = try container.decodeIfPresent(Int.self, forKey: .totalFollowUsers) ?? 0
        totalIllusts = try container.decodeIfPresent(Int.self, forKey: .totalIllusts) ?? 0
        totalManga = try container.decodeIfPresent(Int.self, forKey: .totalManga) ?? 0
        totalNovels = try container.decodeIfPresent(Int.self, forKey: .totalNovels) ?? 0
        totalPublicBookmarks = try container.decodeIfPresent(Int.self, forKey: .totalPublicBookmarks) ?? 0
        backgroundImageURL = Self.decodeURL(container, forKey: .backgroundImageURL)
        twitterAccount = try container.decodeIfPresent(String.self, forKey: .twitterAccount)
        twitterURL = Self.decodeURL(container, forKey: .twitterURL)
    }

    private static func decodeURL(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> URL? {
        guard let raw = try? container.decodeIfPresent(String.self, forKey: key), !raw.isEmpty else {
            return nil
        }
        return URL(string: raw)
    }
}

struct PixivUserPreviewResponseDTO: Decodable, Sendable {
    let userPreviews: [PixivUserPreviewDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case userPreviews = "user_previews"
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userPreviews = try container.decodeIfPresent([PixivUserPreviewDTO].self, forKey: .userPreviews) ?? []
        if let raw = try container.decodeIfPresent(String.self, forKey: .nextURL), !raw.isEmpty {
            nextURL = URL(string: raw)
        } else {
            nextURL = nil
        }
    }

    func toUserPreviewPage() -> UserPreviewPage {
        UserPreviewPage(
            users: userPreviews.compactMap { $0.toDomain() },
            nextURL: nextURL
        )
    }
}

struct PixivUserPreviewDTO: Decodable, Sendable {
    let user: PixivUserDTO
    let illusts: [PixivIllustrationDTO]
    let isMuted: Bool

    enum CodingKeys: String, CodingKey {
        case user
        case illusts
        case isMuted = "is_muted"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        user = try container.decode(PixivUserDTO.self, forKey: .user)
        illusts = try container.decodeIfPresent([PixivIllustrationDTO].self, forKey: .illusts) ?? []
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
    }

    func toDomain() -> UserPreviewItem? {
        guard !isMuted else { return nil }
        let avatar = user.profileImageURLs.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
        return UserPreviewItem(
            id: user.id,
            name: user.name,
            account: user.account,
            avatar: avatar,
            isFollowed: user.isFollowed ?? false,
            works: illusts.compactMap { $0.toArtwork() }
        )
    }
}

struct PixivCommentPageDTO: Decodable, Sendable {
    let totalComments: Int
    let comments: [PixivCommentDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case totalComments = "total_comments"
        case comments
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        totalComments = try container.decodeIfPresent(Int.self, forKey: .totalComments) ?? 0
        comments = try container.decodeIfPresent([PixivCommentDTO].self, forKey: .comments) ?? []
        if let raw = try container.decodeIfPresent(String.self, forKey: .nextURL), !raw.isEmpty {
            nextURL = URL(string: raw)
        } else {
            nextURL = nil
        }
    }

    func toCommentPage() -> CommentPage {
        CommentPage(
            totalComments: max(totalComments, comments.count),
            comments: comments.map { $0.toDomain() },
            nextURL: nextURL
        )
    }
}

struct PixivCommentDTO: Decodable, Sendable {
    let id: Int
    let comment: String
    let date: String
    let user: PixivCommentUserDTO
    let parentComment: PixivParentCommentDTO?
    let hasReplies: Bool
    let stamp: PixivCommentStampDTO?

    enum CodingKeys: String, CodingKey {
        case id
        case comment
        case date
        case user
        case parentComment = "parent_comment"
        case hasReplies = "has_replies"
        case stamp
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        date = try container.decodeIfPresent(String.self, forKey: .date) ?? ""
        user = try container.decode(PixivCommentUserDTO.self, forKey: .user)
        parentComment = try container.decodeIfPresent(PixivParentCommentDTO.self, forKey: .parentComment)
        hasReplies = try container.decodeIfPresent(Bool.self, forKey: .hasReplies) ?? false
        stamp = try container.decodeIfPresent(PixivCommentStampDTO.self, forKey: .stamp)
    }

    func toDomain() -> ArtworkComment {
        let avatar = user.profileImageURLs.medium.map { ArtworkMedia.remote(preview: $0, full: $0) }
        let formattedDate = String(date.prefix(16)).replacingOccurrences(of: "T", with: " ")
        return ArtworkComment(
            id: id,
            text: comment,
            date: formattedDate.isEmpty ? PixivDateFormatting.displayDate(from: date) : formattedDate,
            userID: user.id,
            userName: user.name,
            userAccount: user.account,
            userAvatar: avatar,
            hasReplies: hasReplies,
            parentCommentText: parentComment?.comment.isEmpty == false ? parentComment?.comment : nil,
            parentUserName: parentComment?.user?.name,
            stampURL: stamp?.url
        )
    }
}

struct PixivCommentUserDTO: Decodable, Sendable {
    let id: Int
    let name: String
    let account: String
    let profileImageURLs: PixivProfileImageURLsDTO

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case account
        case profileImageURLs = "profile_image_urls"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "未知用户"
        account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
        profileImageURLs = try container.decodeIfPresent(
            PixivProfileImageURLsDTO.self,
            forKey: .profileImageURLs
        ) ?? PixivProfileImageURLsDTO(medium: nil)
    }
}

struct PixivParentCommentDTO: Decodable, Sendable {
    let comment: String
    let user: PixivCommentUserDTO?

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        user = try container.decodeIfPresent(PixivCommentUserDTO.self, forKey: .user)
    }

    enum CodingKeys: String, CodingKey {
        case comment
        case user
    }
}

struct PixivCommentStampDTO: Decodable, Sendable {
    let id: Int?
    let url: URL?

    enum CodingKeys: String, CodingKey {
        case id = "stamp_id"
        case url = "stamp_url"
    }
}

struct PixivBookmarkDetailResponseDTO: Decodable, Sendable {
    let bookmarkDetail: PixivBookmarkDetailDTO

    enum CodingKeys: String, CodingKey {
        case bookmarkDetail = "bookmark_detail"
    }
}

struct PixivBookmarkDetailDTO: Decodable, Sendable {
    let isBookmarked: Bool
    let tags: [PixivBookmarkDetailTagDTO]
    let restrict: PixivVisibility

    enum CodingKeys: String, CodingKey {
        case isBookmarked = "is_bookmarked"
        case tags
        case restrict
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isBookmarked = try container.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        tags = try container.decodeIfPresent([PixivBookmarkDetailTagDTO].self, forKey: .tags) ?? []
        restrict = try container.decodeIfPresent(PixivVisibility.self, forKey: .restrict) ?? .public
    }

    func toDomain() -> BookmarkDetailInfo {
        BookmarkDetailInfo(
            isBookmarked: isBookmarked,
            visibility: restrict,
            tags: tags.map { BookmarkTagOption(name: $0.name, isRegistered: $0.isRegistered) }
        )
    }
}

struct PixivBookmarkDetailTagDTO: Decodable, Sendable {
    let name: String
    let isRegistered: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case isRegistered = "is_registered"
    }
}

struct PixivBookmarkTagsResponseDTO: Decodable, Sendable {
    let bookmarkTags: [PixivBookmarkTagDTO]
    let nextURL: URL?

    enum CodingKeys: String, CodingKey {
        case bookmarkTags = "bookmark_tags"
        case nextURL = "next_url"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        bookmarkTags = try container.decodeIfPresent([PixivBookmarkTagDTO].self, forKey: .bookmarkTags) ?? []
        if let raw = try container.decodeIfPresent(String.self, forKey: .nextURL), !raw.isEmpty {
            nextURL = URL(string: raw)
        } else {
            nextURL = nil
        }
    }

    func toBookmarkTagPage() -> BookmarkTagPage {
        BookmarkTagPage(
            tags: bookmarkTags.map { BookmarkTagCount(name: $0.name, count: $0.count) },
            nextURL: nextURL
        )
    }
}

struct PixivBookmarkTagDTO: Decodable, Sendable {
    let name: String
    let count: Int
}

struct PixivFollowDetailResponseDTO: Decodable, Sendable {
    let followDetail: PixivFollowDetailDTO

    enum CodingKeys: String, CodingKey {
        case followDetail = "follow_detail"
    }
}

struct PixivFollowDetailDTO: Decodable, Sendable {
    let isFollowed: Bool
    let restrict: PixivVisibility

    enum CodingKeys: String, CodingKey {
        case isFollowed = "is_followed"
        case restrict
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isFollowed = try container.decodeIfPresent(Bool.self, forKey: .isFollowed) ?? false
        restrict = try container.decodeIfPresent(PixivVisibility.self, forKey: .restrict) ?? .public
    }

    func toDomain() -> FollowDetailInfo {
        FollowDetailInfo(isFollowed: isFollowed, visibility: restrict)
    }
}
