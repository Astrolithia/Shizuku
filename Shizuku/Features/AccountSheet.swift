import AuthenticationServices
import SwiftUI

struct AccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(AuthSession.self) private var auth
    @Environment(Library.self) private var library

    @State private var isLaunchingBrowser = false
    @State private var browserError: String?
    @State private var refreshTokenInput = ""
    @State private var showTokenSection = false
    @State private var showAddAccountForm = false
    @State private var refreshStatusMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let account = auth.account, auth.isSignedIn, !showAddAccountForm {
                        signedInContent(account)
                    } else {
                        signedOutContent
                    }
                }
                .padding(20)
            }
            .background(.canvas)
            .navigationTitle(showAddAccountForm ? "添加 Pixiv 账号" : (auth.isSignedIn ? "Pixiv 账号" : "登录 Pixiv"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showAddAccountForm && auth.isSignedIn {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("返回") { showAddAccountForm = false }
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("closeAccountSheet")
                }
            }
        }
        .presentationDetents([.fraction(0.78), .large])
        .presentationDragIndicator(.visible)
    }

    private var signedOutContent: some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.blue)
                    .padding(18)
                    .background(.thinMaterial, in: .circle)

                Text("Shizuku · 雫")
                    .font(.title2.bold())

                Text("登录你的 Pixiv 账号以加载真实推荐流、实时排行榜、关注动态与个人收藏。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 4)

            if let displayedError {
                Label(displayedError, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.red.opacity(0.1), in: .rect(cornerRadius: 12))
            }

            Button {
                Task { await startOAuthLogin() }
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .tint(.canvas)
                    } else {
                        Image(systemName: "person.badge.key.fill")
                    }
                    Text(isWorking ? "正在等待 Pixiv 授权…" : "使用 Pixiv 账号登录")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(.canvas)
                .shizukuGlassCapsule(interactive: true, prominent: true)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .accessibilityIdentifier("pixivOAuthLogin")

            VStack(spacing: 12) {
                Button {
                    withAnimation(.snappy) {
                        showTokenSection.toggle()
                    }
                } label: {
                    HStack {
                        Text("使用 Refresh Token 登录")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showTokenSection ? 90 : 0))
                    }
                    .frame(minHeight: 36)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("refreshTokenToggle")

                if showTokenSection {
                    SecureField("粘贴 Pixiv Refresh Token", text: $refreshTokenInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                        .accessibilityIdentifier("refreshTokenField")

                    Button("验证并登录") {
                        Task { await signInWithRefreshToken() }
                    }
                    .buttonStyle(.glass)
                    .disabled(isWorking || refreshTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("refreshTokenSubmit")
                }
            }
            .padding(14)
            .background(.thinMaterial, in: .rect(cornerRadius: 16))

            Text("授权页面通过 Apple 系统安全浏览器打开，Shizuku 不会接触你的密码；访问令牌仅加密保存在本机钥匙串中。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func signedInContent(_ account: PixivAccount) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                Avatar(url: account.avatarURL, fallbackInitial: String(account.name.prefix(1)), size: 60)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(account.name)
                            .font(.title3.bold())
                        if account.isPremium {
                            Text("Premium")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.orange.opacity(0.18), in: .capsule)
                                .foregroundStyle(.orange)
                        }
                    }
                    Text("@\(account.account)  ·  ID \(account.id)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(.thinMaterial, in: .rect(cornerRadius: 18))

            if let refreshStatusMessage {
                Label(refreshStatusMessage, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.green.opacity(0.1), in: .rect(cornerRadius: 12))
            }

            if let displayedError {
                Label(displayedError, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.red.opacity(0.1), in: .rect(cornerRadius: 12))
            }

            if auth.savedAccounts.count > 1 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("已保存账号（\(auth.savedAccounts.count)）")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 4)

                    VStack(spacing: 8) {
                        ForEach(auth.savedAccounts, id: \.id) { saved in
                            let isCurrent = saved.id == account.id
                            HStack(spacing: 10) {
                                Avatar(url: saved.avatarURL, fallbackInitial: String(saved.name.prefix(1)), size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(saved.name)
                                        .font(.subheadline.bold())
                                        .lineLimit(1)
                                    Text("@\(saved.account)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if isCurrent {
                                    Label("当前", systemImage: "checkmark.circle.fill")
                                        .font(.caption.bold())
                                        .foregroundStyle(.green)
                                } else {
                                    Button("切换") {
                                        Task {
                                            await auth.switchAccount(id: saved.id)
                                            library.clearLiveCaches()
                                            dismiss()
                                        }
                                    }
                                    .font(.caption.bold())
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(12)
                            .background(.thinMaterial, in: .rect(cornerRadius: 14))
                        }
                    }
                }
            }

            VStack(spacing: 10) {
                Button {
                    showAddAccountForm = true
                } label: {
                    Label("添加其他 Pixiv 账号", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("addAnotherAccountButton")

                Button {
                    Task { await refreshSession() }
                } label: {
                    Label("刷新登录凭证", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.glass)
                .disabled(isWorking)

                Button(role: .destructive) {
                    auth.signOut()
                    library.clearLiveCaches()
                    dismiss()
                } label: {
                    Label("退出当前账号", systemImage: "rectangle.portrait.and.arrow.right")
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("signOutButton")
            }
        }
    }

    private var displayedError: String? {
        browserError ?? auth.errorMessage
    }

    private var isWorking: Bool {
        isLaunchingBrowser || auth.isAuthenticating
    }

    private func startOAuthLogin() async {
        guard !isWorking else { return }
        isLaunchingBrowser = true
        browserError = nil
        auth.clearError()
        defer { isLaunchingBrowser = false }

        do {
            let preparation = auth.prepareAuthorization()
            let callbackURL = try await webAuthenticationSession.authenticate(
                using: preparation.url,
                callback: .customScheme(PixivConfiguration.oauthCallbackScheme),
                preferredBrowserSession: .shared,
                additionalHeaderFields: [:]
            )
            let code = try PKCE.authorizationCode(from: callbackURL)
            try await auth.completeLogin(code: code, codeVerifier: preparation.codeVerifier)
            library.clearLiveCaches()
            dismiss()
        } catch {
            let nsError = error as NSError
            let canceled = nsError.domain == ASWebAuthenticationSessionError.errorDomain
                && nsError.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
            if !canceled, auth.errorMessage == nil {
                browserError = error.localizedDescription
            }
        }
    }

    private func signInWithRefreshToken() async {
        browserError = nil
        auth.clearError()
        do {
            try await auth.signIn(refreshToken: refreshTokenInput)
            refreshTokenInput = ""
            library.clearLiveCaches()
            dismiss()
        } catch {
            return
        }
    }

    private func refreshSession() async {
        browserError = nil
        refreshStatusMessage = nil
        do {
            _ = try await auth.forceRefreshAccessToken()
            refreshStatusMessage = "登录凭证已刷新"
        } catch {
            browserError = error.localizedDescription
        }
    }
}
