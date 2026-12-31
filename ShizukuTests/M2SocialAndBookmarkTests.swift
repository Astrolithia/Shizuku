import Foundation
import Testing
@testable import Shizuku

@Suite("M2 画师主页、评论与收藏增强接口")
struct M2SocialAndBookmarkTests {
    @Test("画师详情、作品类型切换与关注/粉丝列表接口解码")
    func artistDetailWorksAndConnections() async throws {
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let body: String
            switch path {
            case "/v1/user/detail":
                #expect(items.first(where: { $0.name == "user_id" })?.value == "9001")
                body = """
                {
                  "user": {
                    "id": 9001,
                    "name": "青井",
                    "account": "aoi_art",
                    "profile_image_urls": { "medium": "https://i.pximg.net/user/aoi.jpg" },
                    "comment": "喜欢画盛夏与海。",
                    "is_followed": true
                  },
                  "profile": {
                    "webpage": "https://example.com/aoi",
                    "region": "东京",
                    "job": "插画师",
                    "total_follow_users": 42,
                    "total_illusts": 18,
                    "total_manga": 3,
                    "total_novels": 0,
                    "total_illust_bookmarks_public": 120,
                    "background_image_url": "https://i.pximg.net/bg/aoi.jpg",
                    "twitter_account": "aoi_tw",
                    "twitter_url": "https://x.com/aoi_tw"
                  }
                }
                """
            case "/v1/user/illusts":
                #expect(items.first(where: { $0.name == "type" })?.value == "manga")
                body = """
                {
                  "illusts": [
                    {
                      "id": 8801,
                      "title": "夏日短篇漫画",
                      "type": "manga",
                      "image_urls": { "large": "https://i.pximg.net/c/600x1200/m1.jpg" },
                      "user": { "id": 9001, "name": "青井", "account": "aoi_art", "profile_image_urls": {} },
                      "tags": [],
                      "create_date": "2026-07-27T12:00:00+09:00",
                      "page_count": 4,
                      "meta_pages": [],
                      "is_bookmarked": false,
                      "is_muted": false
                    }
                  ],
                  "next_url": null
                }
                """
            case "/v1/user/following":
                #expect(items.first(where: { $0.name == "restrict" })?.value == "private")
                body = """
                {
                  "user_previews": [
                    {
                      "user": {
                        "id": 9002,
                        "name": "日和",
                        "account": "hiyori",
                        "profile_image_urls": { "medium": "https://i.pximg.net/user/hiyori.jpg" },
                        "is_followed": true
                      },
                      "illusts": [],
                      "is_muted": false
                    },
                    {
                      "user": {
                        "id": 9999,
                        "name": "Muted",
                        "account": "muted",
                        "profile_image_urls": {}
                      },
                      "illusts": [],
                      "is_muted": true
                    }
                  ],
                  "next_url": "https://app-api.pixiv.net/v1/user/following?offset=30"
                }
                """
            default:
                body = "{}"
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let profile = try await client.userDetail(userID: 9001)
        #expect(profile.name == "青井")
        #expect(profile.account == "aoi_art")
        #expect(profile.totalIllusts == 18)
        #expect(profile.totalManga == 3)
        #expect(profile.totalFollowUsers == 42)
        #expect(profile.region == "东京")
        #expect(profile.twitterAccount == "aoi_tw")
        #expect(profile.background?.fullURL?.absoluteString == "https://i.pximg.net/bg/aoi.jpg")

        let mangaPage = try await client.userWorks(userID: 9001, type: .manga)
        #expect(mangaPage.works.map(\.id) == [8801])

        let connections = try await client.userConnections(userID: 9001, kind: .following, visibility: .private)
        #expect(connections.users.map(\.id) == [9002])
        #expect(connections.nextURL?.absoluteString == "https://app-api.pixiv.net/v1/user/following?offset=30")
    }

    @Test("评论列表、楼中楼回复与发表评论表单参数")
    func commentsRepliesAndPosting() async throws {
        let recordedForm = FormCapture()
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let body: String
            switch path {
            case "/v3/illust/comments":
                body = """
                {
                  "total_comments": 2,
                  "comments": [
                    {
                      "id": 701,
                      "comment": "色彩太棒了",
                      "date": "2026-07-27T14:20:00+09:00",
                      "user": { "id": 11, "name": "花音", "account": "kanon", "profile_image_urls": {} },
                      "has_replies": true
                    }
                  ],
                  "next_url": null
                }
                """
            case "/v2/illust/comment/replies":
                body = """
                {
                  "comments": [
                    {
                      "id": 702,
                      "comment": "感谢支持！",
                      "date": "2026-07-27T15:00:00+09:00",
                      "user": { "id": 9001, "name": "青井", "account": "aoi", "profile_image_urls": {} },
                      "parent_comment": {
                        "comment": "色彩太棒了",
                        "user": { "id": 11, "name": "花音", "account": "kanon", "profile_image_urls": {} }
                      },
                      "has_replies": false
                    }
                  ]
                }
                """
            case "/v1/illust/comment/add":
                recordedForm.set(Self.bodyString(from: request))
                body = "{}"
            default:
                body = "{}"
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let page = try await client.comments(illustID: 101)
        #expect(page.totalComments == 2)
        #expect(page.comments.count == 1)
        #expect(page.comments[0].hasReplies)

        let replies = try await client.commentReplies(commentID: 701)
        #expect(replies.comments.count == 1)
        #expect(replies.comments[0].parentUserName == "花音")

        try await client.postComment(illustID: 101, comment: "很喜欢", parentCommentID: 701)
        #expect(recordedForm.value.contains("illust_id=101"))
        #expect(recordedForm.value.contains("parent_comment_id=701"))
    }

    @Test("收藏详情、标签列表与私密带标签收藏请求")
    func bookmarkDetailTagsAndPrivateMutation() async throws {
        let recordedForm = FormCapture()
        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let body: String
            switch path {
            case "/v2/illust/bookmark/detail":
                body = """
                {
                  "bookmark_detail": {
                    "is_bookmarked": true,
                    "restrict": "private",
                    "tags": [
                      { "name": "星空", "is_registered": true },
                      { "name": "背景", "is_registered": false }
                    ]
                  }
                }
                """
            case "/v1/user/bookmark-tags/illust":
                #expect(items.first(where: { $0.name == "restrict" })?.value == "private")
                body = """
                {
                  "bookmark_tags": [
                    { "name": "星空", "count": 5 },
                    { "name": "壁纸", "count": 2 }
                  ],
                  "next_url": null
                }
                """
            case "/v2/illust/bookmark/add":
                recordedForm.set(Self.bodyString(from: request))
                body = "{}"
            case "/v1/user/bookmarks/illust":
                #expect(items.first(where: { $0.name == "restrict" })?.value == "private")
                #expect(items.first(where: { $0.name == "tag" })?.value == "星空")
                body = #"{"illusts": [], "next_url": null}"#
            default:
                body = "{}"
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = PixivAPIClient(
            session: session,
            tokenProvider: { "tok" },
            tokenRefresher: { "tok" }
        )

        let detail = try await client.bookmarkDetail(illustID: 101)
        #expect(detail.isBookmarked)
        #expect(detail.visibility == .private)
        #expect(detail.tags.map(\.name) == ["星空", "背景"])
        #expect(detail.tags[0].isRegistered)

        let tagPage = try await client.bookmarkTags(userID: 42, visibility: .private)
        #expect(tagPage.tags.map(\.name) == ["星空", "壁纸"])

        try await client.setBookmark(illustID: 101, bookmarked: true, visibility: .private, tags: ["星空", "壁纸"])
        #expect(recordedForm.value.contains("illust_id=101"))
        #expect(recordedForm.value.contains("restrict=private"))
        #expect(recordedForm.value.contains("tags%5B%5D="))

        let filtered = try await client.bookmarks(userID: 42, visibility: .private, tag: "星空")
        #expect(filtered.works.isEmpty)
    }

    @Test("离线模式下私密收藏标签筛选与本地发表/回复评论闭环")
    @MainActor
    func offlineBookmarkTagsAndComments() async throws {
        let auth = AuthSession(credentialStore: InMemoryCredentialStore())
        let defaults = UserDefaults(suiteName: "Shizuku.M2Tests.\(UUID().uuidString)")!
        let catalog = SampleCatalog()
        let library = Library(
            catalog: catalog,
            auth: auth,
            api: PixivAPIClient(tokenProvider: { "" }, tokenRefresher: { "" }),
            defaults: defaults
        )

        let work = try #require(catalog.works.first)
        try await library.saveBookmark(for: work, visibility: .private, tags: ["海边", "壁纸"])

        #expect(library.offlineBookmarkedWorks(visibility: .public, tag: nil).isEmpty)
        #expect(library.offlineBookmarkedWorks(visibility: .private, tag: nil).map(\.id) == [work.id])
        #expect(library.offlineBookmarkedWorks(visibility: .private, tag: "壁纸").map(\.id) == [work.id])
        #expect(library.offlineBookmarkTags(visibility: .private).map(\.name).contains("壁纸"))

        let initialComments = try await library.loadComments(for: work.id)
        try await library.postComment(for: work.id, text: "测试评论", parentCommentID: nil)
        let afterPost = try await library.loadComments(for: work.id)
        #expect(afterPost.totalComments == initialComments.totalComments + 1)
        #expect(afterPost.comments.first?.text == "测试评论")

        let firstID = try #require(afterPost.comments.first?.id)
        try await library.postComment(for: work.id, text: "楼中楼回复", parentCommentID: firstID)
        let replies = try await library.loadCommentReplies(commentID: firstID)
        #expect(replies.comments.map(\.text) == ["楼中楼回复"])
    }

    private static func bodyString(from request: URLRequest) -> String {
        if let body = request.httpBody {
            return String(data: body, encoding: .utf8) ?? ""
        }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

private final class FormCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = ""

    var value: String { lock.withLock { storage } }

    func set(_ newValue: String) {
        lock.withLock { storage = newValue }
    }
}
