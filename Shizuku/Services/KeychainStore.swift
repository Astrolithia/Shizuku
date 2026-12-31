import Foundation
import Security

protocol CredentialStoring: Sendable {
    func load() -> StoredCredentials?
    func save(_ credentials: StoredCredentials) throws
    func clear()
    func loadAll() -> [StoredCredentials]
    func saveAll(_ credentials: [StoredCredentials]) throws
}

extension CredentialStoring {
    func loadAll() -> [StoredCredentials] {
        load().map { [$0] } ?? []
    }

    func saveAll(_ credentials: [StoredCredentials]) throws {}
}

enum KeychainError: LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status):
            "钥匙串访问失败（错误码 \(status)）。"
        }
    }
}

struct KeychainCredentialStore: CredentialStoring {
    private let service: String
    private let account: String
    private let vaultAccount: String

    init(
        service: String = "com.astrolithia.Shizuku.pixiv",
        account: String = "oauth-credentials",
        vaultAccount: String = "oauth-accounts-vault"
    ) {
        self.service = service
        self.account = account
        self.vaultAccount = vaultAccount
    }

    func load() -> StoredCredentials? {
        guard let data = loadData(for: account) else { return nil }
        return try? JSONDecoder().decode(StoredCredentials.self, from: data)
    }

    func save(_ credentials: StoredCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        try saveData(data, for: account)
    }

    func clear() {
        deleteData(for: account)
    }

    func loadAll() -> [StoredCredentials] {
        var result: [StoredCredentials] = []
        if let data = loadData(for: vaultAccount),
           let decoded = try? JSONDecoder().decode([StoredCredentials].self, from: data) {
            result = decoded
        }
        if let active = load(), !result.contains(where: { $0.user.id == active.user.id }) {
            result.insert(active, at: 0)
        }
        return result
    }

    func saveAll(_ credentials: [StoredCredentials]) throws {
        if credentials.isEmpty {
            deleteData(for: vaultAccount)
            return
        }
        let data = try JSONEncoder().encode(credentials)
        try saveData(data, for: vaultAccount)
    }

    private func loadData(for accountKey: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return data
    }

    private func saveData(_ data: Data, for accountKey: String) throws {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainError.unexpectedStatus(addStatus)
            }
            return
        }
        throw KeychainError.unexpectedStatus(updateStatus)
    }

    private func deleteData(for accountKey: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(query as CFDictionary)
    }
}

final class InMemoryCredentialStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: StoredCredentials?
    private var vault: [StoredCredentials]

    init(initial: StoredCredentials? = nil) {
        self.stored = initial
        self.vault = initial.map { [$0] } ?? []
    }

    func load() -> StoredCredentials? {
        lock.withLock { stored }
    }

    func save(_ credentials: StoredCredentials) throws {
        lock.withLock { stored = credentials }
    }

    func clear() {
        lock.withLock { stored = nil }
    }

    func loadAll() -> [StoredCredentials] {
        lock.withLock {
            var list = vault
            if let active = stored, !list.contains(where: { $0.user.id == active.user.id }) {
                list.insert(active, at: 0)
            }
            return list
        }
    }

    func saveAll(_ credentials: [StoredCredentials]) throws {
        lock.withLock { vault = credentials }
    }
}
