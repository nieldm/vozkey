import Foundation
import Security

/// Secrets of one namespace (a plugin's tokens and API keys), by name. They never go in
/// `SettingsStorage`: they stay on this device and out of backups and exports.
protocol SecretStore: AnyObject {
    /// nil when nothing is saved under `name`.
    func read(_ name: String) throws -> Data?
    func write(_ secret: Data, for name: String) throws
    func delete(_ name: String) throws
    /// Every secret of the namespace, as «Olvidar cuenta» needs.
    func deleteAll() throws
}

struct KeychainError: Error, Equatable {
    let status: OSStatus
}

/// Secrets in the Keychain, readable after the first unlock and only on this device.
final class KeychainSecretStore: SecretStore {
    private let service: String

    init(namespace: String) { service = "VozKey.\(namespace)" }

    func read(_ name: String) throws -> Data? {
        var query = query(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    func write(_ secret: Data, for name: String) throws {
        let update = [kSecValueData as String: secret,
                      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
        let status = SecItemUpdate(query(name) as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }
        try check(SecItemAdd(query(name).merging(update) { $1 } as CFDictionary, nil))
    }

    func delete(_ name: String) throws { try remove(query(name)) }
    func deleteAll() throws { try remove(query(nil)) }

    private func query(_ name: String?) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let name { query[kSecAttrAccount as String] = name }
        return query
    }

    private func remove(_ query: [String: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw KeychainError(status: status) }
    }
}

/// Secrets that live only as long as the object: tests and previews.
final class InMemorySecretStore: SecretStore {
    private var secrets: [String: Data] = [:]

    func read(_ name: String) throws -> Data? { secrets[name] }
    func write(_ secret: Data, for name: String) throws { secrets[name] = secret }
    func delete(_ name: String) throws { secrets[name] = nil }
    func deleteAll() throws { secrets = [:] }
}
