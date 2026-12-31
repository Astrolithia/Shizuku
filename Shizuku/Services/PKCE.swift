import CryptoKit
import Foundation

enum PKCEError: LocalizedError, Equatable, Sendable {
    case authorizationDenied(String)
    case invalidCallback

    var errorDescription: String? {
        switch self {
        case let .authorizationDenied(message):
            "Pixiv 未完成授权：\(message)"
        case .invalidCallback:
            "Pixiv 返回的回调地址无效，未获取到授权码。"
        }
    }
}

enum PKCE {
    static func makeAuthorizationPreparation(
        apiBaseURL: URL = PixivConfiguration.apiBaseURL,
        verifier: String? = nil
    ) -> AuthorizationPreparation {
        let codeVerifier = verifier ?? randomVerifier(length: 64)
        let challenge = codeChallenge(for: codeVerifier)
        var components = URLComponents(
            url: apiBaseURL.appending(path: "/web/v1/login"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "client", value: "pixiv-android")
        ]
        return AuthorizationPreparation(url: components.url!, codeVerifier: codeVerifier)
    }

    static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func authorizationCode(from callbackURL: URL) throws -> String {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let errorMessage = queryValue("error_description", in: items) ?? queryValue("error", in: items),
           !errorMessage.isEmpty {
            throw PKCEError.authorizationDenied(errorMessage)
        }
        guard callbackURL.scheme?.lowercased() == PixivConfiguration.oauthCallbackScheme,
              callbackURL.host?.lowercased() == "account",
              let code = queryValue("code", in: items),
              !code.isEmpty
        else {
            throw PKCEError.invalidCallback
        }
        return code
    }

    private static func queryValue(_ name: String, in items: [URLQueryItem]) -> String? {
        items.first(where: { $0.name == name })?.value
    }

    private static func randomVerifier(length: Int) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &generator)! })
    }
}
