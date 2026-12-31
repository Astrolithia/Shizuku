import Foundation

enum PixivAPIError: LocalizedError, Equatable, Sendable {
    case authenticationRequired
    case invalidURL
    case invalidResponse
    case unauthorized(String)
    case server(statusCode: Int, message: String)
    case decoding(String)
    case invalidImage

    var isAuthFailure: Bool {
        switch self {
        case .authenticationRequired, .unauthorized:
            true
        case let .server(statusCode, message):
            statusCode == 401 || (statusCode == 400 && message.localizedStandardContains("OAuth"))
        default:
            false
        }
    }

    var errorDescription: String? {
        switch self {
        case .authenticationRequired:
            "请先登录 Pixiv 账号。"
        case .invalidURL:
            "请求地址无效。"
        case .invalidResponse:
            "服务器返回了无效响应。"
        case let .unauthorized(message):
            message.isEmpty ? "登录凭证已失效，请重新登录。" : "登录凭证已失效：\(message)"
        case let .server(statusCode, message):
            message.isEmpty ? "Pixiv 请求失败（HTTP \(statusCode)）。" : "Pixiv 请求失败（\(statusCode)）：\(message)"
        case let .decoding(detail):
            "解析 Pixiv 数据失败：\(detail)"
        case .invalidImage:
            "图片加载失败。"
        }
    }

    static func parseErrorMessage(from data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        if let error = json["error"] as? [String: Any] {
            if let userMessage = error["user_message"] as? String, !userMessage.isEmpty {
                return userMessage
            }
            if let message = error["message"] as? String, !message.isEmpty {
                return message
            }
        }
        if let errors = json["errors"] as? [String: Any],
           let system = errors["system"] as? [String: Any],
           let message = system["message"] as? String, !message.isEmpty {
            return message
        }
        if let description = json["error_description"] as? String, !description.isEmpty {
            return description
        }
        if let error = json["error"] as? String, !error.isEmpty {
            return error
        }
        return ""
    }
}

struct PixivAuthService: Sendable {
    private let session: URLSession
    private let oauthBaseURL: URL
    private let apiBaseURL: URL

    init(
        session: URLSession = .shared,
        oauthBaseURL: URL = PixivConfiguration.oauthBaseURL,
        apiBaseURL: URL = PixivConfiguration.apiBaseURL
    ) {
        self.session = session
        self.oauthBaseURL = oauthBaseURL
        self.apiBaseURL = apiBaseURL
    }

    func prepareAuthorization() -> AuthorizationPreparation {
        PKCE.makeAuthorizationPreparation(apiBaseURL: apiBaseURL)
    }

    func exchangeAuthorizationCode(_ code: String, codeVerifier: String) async throws -> AuthTokenResponse {
        try await postToken([
            ("client_id", PixivConfiguration.clientID),
            ("client_secret", PixivConfiguration.clientSecret),
            ("grant_type", "authorization_code"),
            ("code", code),
            ("code_verifier", codeVerifier),
            ("redirect_uri", PixivConfiguration.oauthRedirectURI),
            ("include_policy", "true")
        ])
    }

    func refreshToken(_ refreshToken: String) async throws -> AuthTokenResponse {
        try await postToken([
            ("client_id", PixivConfiguration.clientID),
            ("client_secret", PixivConfiguration.clientSecret),
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("include_policy", "true")
        ])
    }

    private func postToken(_ form: [(String, String)]) async throws -> AuthTokenResponse {
        var request = URLRequest(url: oauthBaseURL.appending(path: "/auth/token"))
        request.httpMethod = "POST"
        request.httpBody = PixivConfiguration.formEncodedBody(form)
        for (header, value) in PixivConfiguration.standardHeaders() {
            request.setValue(value, forHTTPHeaderField: header)
        }
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse else {
            throw PixivAPIError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = PixivAPIError.parseErrorMessage(from: data)
            if http.statusCode == 400 || http.statusCode == 401 {
                throw PixivAPIError.unauthorized(message)
            }
            throw PixivAPIError.server(statusCode: http.statusCode, message: message)
        }

        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(AuthTokenEnvelope.self, from: data) {
            return envelope.response
        }
        do {
            return try decoder.decode(AuthTokenResponse.self, from: data)
        } catch {
            throw PixivAPIError.decoding(error.localizedDescription)
        }
    }
}
