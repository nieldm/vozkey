import Foundation
import Security
import Testing
@testable import VozKey

struct SecretStoreTests {
    enum Backend: CaseIterable {
        case memory, keychain

        func make() -> any SecretStore {
            switch self {
            case .memory: InMemorySecretStore()
            case .keychain: KeychainSecretStore(namespace: "SecretStoreTests-\(UUID())")
            }
        }
    }

    private let token = Data("access-token".utf8)

    @Test(arguments: Backend.allCases) func nothingSavedReadsNil(_ backend: Backend) throws {
        #expect(try backend.make().read("token") == nil)
    }

    @Test(arguments: Backend.allCases) func aWrittenSecretReadsBackAndCanBeReplaced(_ backend: Backend) throws {
        let secrets = backend.make()
        try secrets.write(token, for: "token")
        #expect(try secrets.read("token") == token)
        try secrets.write(Data("renewed".utf8), for: "token")
        #expect(try secrets.read("token") == Data("renewed".utf8))
        try secrets.deleteAll()
    }

    @Test(arguments: Backend.allCases) func deleteRemovesOneAndDeleteAllEvery(_ backend: Backend) throws {
        let secrets = backend.make()
        try secrets.write(token, for: "token")
        try secrets.write(token, for: "refresh")
        try secrets.delete("token")
        #expect(try secrets.read("token") == nil)
        #expect(try secrets.read("refresh") == token)
        try secrets.deleteAll()
        #expect(try secrets.read("refresh") == nil)
        try secrets.delete("never saved")
    }

    @Test func namespacesDoNotShareSecrets() throws {
        let spotify = KeychainSecretStore(namespace: "SecretStoreTests-spotify-\(UUID())")
        let other = KeychainSecretStore(namespace: "SecretStoreTests-other-\(UUID())")
        try spotify.write(token, for: "token")
        #expect(try other.read("token") == nil)
        try other.deleteAll()
        #expect(try spotify.read("token") == token)
        try spotify.deleteAll()
    }

    /// The ADR's promise: readable after the first unlock, never leaves the device.
    @Test func keychainItemsStayOnThisDevice() throws {
        let namespace = "SecretStoreTests-\(UUID())"
        let secrets = KeychainSecretStore(namespace: namespace)
        try secrets.write(token, for: "token")
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "VozKey.\(namespace)",
                                    kSecAttrAccount as String: "token", kSecReturnAttributes as String: true]
        var result: AnyObject?
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let accessible = (result as? [String: Any])?[kSecAttrAccessible as String] as? String
        #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        try secrets.deleteAll()
    }
}
