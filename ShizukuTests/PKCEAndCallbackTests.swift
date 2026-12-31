import Foundation
import Testing
@testable import Shizuku

@Suite("PKCE 与 OAuth 回调")
struct PKCEAndCallbackTests {
    @Test("RFC 7636 S256 challenge 计算正确")
    func rfc7636Vector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let challenge = PKCE.codeChallenge(for: verifier)
        #expect(challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test("授权地址包含 PKCE 参数与客户端标识")
    func authorizationURLParameters() {
        let prep = PKCE.makeAuthorizationPreparation(verifier: "test-verifier-1234567890")
        let components = URLComponents(url: prep.url, resolvingAgainstBaseURL: false)
        let query = Dictionary(uniqueKeysWithValues: (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        #expect(components?.host == "app-api.pixiv.net")
        #expect(components?.path == "/web/v1/login")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["client"] == "pixiv-android")
        #expect(query["code_challenge"] == PKCE.codeChallenge(for: "test-verifier-1234567890"))
    }

    @Test("解析有效的 pixiv:// 回调授权码")
    func validCallbackURL() throws {
        let url = URL(string: "pixiv://account/login?code=abc123XYZ&via=login")!
        let code = try PKCE.authorizationCode(from: url)
        #expect(code == "abc123XYZ")
    }

    @Test("拒绝无效回调或错误回调")
    func invalidAndErrorCallbacks() {
        let denied = URL(string: "pixiv://account/login?error=access_denied&error_description=cancelled")!
        #expect(throws: PKCEError.authorizationDenied("cancelled")) {
            _ = try PKCE.authorizationCode(from: denied)
        }

        let wrongScheme = URL(string: "https://example.com/account/login?code=abc")!
        #expect(throws: PKCEError.invalidCallback) {
            _ = try PKCE.authorizationCode(from: wrongScheme)
        }
    }

    @Test("标准请求头包含签名时间和 MD5 哈希")
    func standardHeadersContainClientHash() {
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let headers = PixivConfiguration.standardHeaders(accessToken: "tok_123", date: fixedDate)
        let time = headers["X-Client-Time"] ?? ""
        #expect(time == "2023-11-14T22:13:20+00:00")
        #expect(headers["X-Client-Hash"] == PixivConfiguration.md5(time + PixivConfiguration.hashSalt))
        #expect(headers["Authorization"] == "Bearer tok_123")
    }
}
