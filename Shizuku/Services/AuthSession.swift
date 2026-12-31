import Foundation
import Observation

@MainActor
@Observable
final class AuthSession {
    private(set) var account: PixivAccount?
    private(set) var savedAccounts: [PixivAccount] = []
    private(set) var isRestoring = true
    private(set) var isAuthenticating = false
    private(set) var errorMessage: String?

    private let authService: PixivAuthService
    private let credentialStore: any CredentialStoring
    private var credentials: StoredCredentials?
    private var credentialsVault: [StoredCredentials] = []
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

        var all = credentialStore.loadAll()
        let active = credentialStore.load() ?? all.first
        guard let stored = active else {
            credentials = nil
            account = nil
            credentialsVault = []
            savedAccounts = []
            return
        }
        if !all.contains(where: { $0.user.id == stored.user.id }) {
            all.insert(stored, at: 0)
        }
        credentialsVault = all
        savedAccounts = all.map(\.user)
        try? credentialStore.saveAll(all)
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

    func switchAccount(id: String) async {
        guard let target = credentialsVault.first(where: { $0.user.id == id }) else { return }
        guard target.user.id != account?.id else { return }

        inFlightRefresh?.cancel()
        inFlightRefresh = nil
        do {
            try credentialStore.save(target)
            credentials = target
            account = target.user
            errorMessage = nil
            if target.needsRefresh() {
                _ = try? await forceRefreshAccessToken()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeAccount(id: String) {
        credentialsVault.removeAll { $0.user.id == id }
        savedAccounts = credentialsVault.map(\.user)
        try? credentialStore.saveAll(credentialsVault)

        if account?.id == id {
            inFlightRefresh?.cancel()
            inFlightRefresh = nil
            if let fallback = credentialsVault.first {
                try? credentialStore.save(fallback)
                credentials = fallback
                account = fallback.user
                errorMessage = nil
            } else {
                credentials = nil
                account = nil
                errorMessage = nil
                credentialStore.clear()
            }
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
        if let activeID = account?.id {
            credentialsVault.removeAll { $0.user.id == activeID }
            savedAccounts = credentialsVault.map(\.user)
            try? credentialStore.saveAll(credentialsVault)
        }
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
        credentialsVault.removeAll { $0.user.id == updated.user.id }
        credentialsVault.insert(updated, at: 0)
        try? credentialStore.saveAll(credentialsVault)
        savedAccounts = credentialsVault.map(\.user)
        credentials = updated
        account = response.user
        errorMessage = nil
    }
}
