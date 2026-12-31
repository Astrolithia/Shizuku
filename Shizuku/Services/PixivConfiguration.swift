import CryptoKit
import Foundation

enum PixivConfiguration {
    static let apiBaseURL = URL(string: "https://app-api.pixiv.net")!
    static let oauthBaseURL = URL(string: "https://oauth.secure.pixiv.net")!
    static let oauthRedirectURI = "https://app-api.pixiv.net/web/v1/users/auth/pixiv/callback"
    static let oauthCallbackScheme = "pixiv"
    static let imageReferer = "https://app-api.pixiv.net/"

    // Public Pixiv Android App OAuth parameters used by third-party clients (PKCE S256).
    static let clientID = "MOBrBDS8blbauoSck0ZfDbtuzpyT"
    static let clientSecret = "lsACyCD94FhDUtGTXi3QzcFE2uU1hqtDaKeqrdwj"
    static let hashSalt = "28c1fdd170a5204386cb1313c7077b34f83e4aaf4aa829ce78c231e05b0bae2c"
    static let userAgent = "PixivAndroidApp/5.0.234 (Android 11; Pixel 5)"

    static func standardHeaders(
        accessToken: String? = nil,
        date: Date = .now
    ) -> [String: String] {
        let timestamp = clientTime(from: date)
        var headers: [String: String] = [
            "X-Client-Time": timestamp,
            "X-Client-Hash": md5(timestamp + hashSalt),
            "User-Agent": userAgent,
            "Accept-Language": "zh-CN",
            "App-OS": "Android",
            "App-OS-Version": "11",
            "App-Version": "5.0.234"
        ]
        if let accessToken {
            headers["Authorization"] = "Bearer \(accessToken)"
        }
        return headers
    }

    static func formEncodedBody(_ values: [(String, String)]) -> Data {
        var components = URLComponents()
        components.queryItems = values.map { URLQueryItem(name: $0.0, value: $0.1) }
        return Data((components.percentEncodedQuery ?? "").utf8)
    }

    static func clientTime(from date: Date = .now) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime, .withColonSeparatorInTimeZone]
        return formatter.string(from: date).replacingOccurrences(of: "Z", with: "+00:00")
    }

    static func md5(_ input: String) -> String {
        Insecure.MD5.hash(data: Data(input.utf8))
            .map { String(format: "%02hhx", $0) }
            .joined()
    }
}
