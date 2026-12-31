import Foundation
import Observation

@MainActor
@Observable
final class AuthSession {
    private(set) var account: PixivAccount?
    private(set) var isRestoring = true
    private(set) var isAuthenticating = false
    private(set) var errorMessage: String?

    private let authService: PixivAuthService
    private let credentialStore: any CredentialStoring
    private var credentials: StoredCredentials?
    private var inFlightRefresh: Task<String, Error>?

    init(
        authService: PixivAuthService = PixivAuthService(),
        credentialStore: any CredentialStoring = KeychainCredentialStore()
    ) {
        self.authService = authService
        self.credentialStore = credentialStore
    }

    var isSignedIn: Bool {
        account != nil && credentials != nil
    }

    var userID: Int? {
        account?.numericID
    }

    func restore() async {
        guard isRestoring else { return }
        defer { isRestoring = false }

        guard let stored = credentialStore.load() else {
            credentials = nil
            account = nil
            return
        }
        credentials = stored
        account = stored.user

        if !stored.needsRefresh() {
            return
        }

        do {
            _ = try await forceRefreshAccessToken()
        } catch let error as PixivAPIError where error.isAuthFailure {
            signOut()
            errorMessage = "登录状态已过期，请重新登录 Pixiv。"
        } catch {
            // Keep stored credentials for retry when network recovers.
            errorMessage = error.localizedDescription
        }
    }

    func prepareAuthorization() -> AuthorizationPreparation {
        authService.prepareAuthorization()
    }

    func completeLogin(code: String, codeVerifier: String) async throws {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        try await runAuthentication {
            try await self.authService.exchangeAuthorizationCode(trimmed, codeVerifier: codeVerifier)
        }
    }

    func signIn(refreshToken: String) async throws {
        let trimmed = refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let message = "请输入有效的 Refresh Token。"
            errorMessage = message
            throw PixivAPIError.unauthorized(message)
        }
        try await runAuthentication {
            try await self.authService.refreshToken(trimmed)
        }
    }

    func validAccessToken() async throws -> String {
        guard let credentials else {
            throw PixivAPIError.authenticationRequired
        }
        if !credentials.needsRefresh() {
            return credentials.accessToken
        }
        return try await forceRefreshAccessToken()
    }

    func forceRefreshAccessToken() async throws -> String {
        if let existing = inFlightRefresh {
            return try await existing.value
        }
        guard let refreshToken = credentials?.refreshToken else {
            throw PixivAPIError.authenticationRequired
        }
        let service = authService
        let task = Task<String, Error> {
            let response = try await service.refreshToken(refreshToken)
            try await MainActor.run {
                try self.apply(response)
            }
            return response.accessToken
        }
        inFlightRefresh = task
        defer { inFlightRefresh = nil }
        do {
            return try await task.value
        } catch let error as PixivAPIError where error.isAuthFailure {
            signOut()
            errorMessage = "登录已过期，请重新登录。"
            throw error
        }
    }

    func signOut() {
        inFlightRefresh?.cancel()
        inFlightRefresh = nil
        credentials = nil
        account = nil
        errorMessage = nil
        credentialStore.clear()
    }

    func clearError() {
        errorMessage = nil
    }

    private func runAuthentication(
        _ operation: @escaping () async throws -> AuthTokenResponse
    ) async throws {
        isAuthenticating = true
        errorMessage = nil
        defer { isAuthenticating = false }
        do {
            let response = try await operation()
            try apply(response)
        } catch {
            errorMessage = error.localizedDescription
            throw error
        }
    }

    private func apply(_ response: AuthTokenResponse) throws {
        let updated = StoredCredentials(
            accessToken: response.accessToken,
            refreshToken: response.refreshToken,
            expirationDate: Date().addingTimeInterval(TimeInterval(response.expiresIn)),
            user: response.user
        )
        try credentialStore.save(updated)
        credentials = updated
        account = response.user
        errorMessage = nil
    }
}
