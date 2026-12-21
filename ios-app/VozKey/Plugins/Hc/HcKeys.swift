import CryptoKit
import Foundation

/// The iPhone's SSH key for the Mac: Ed25519, made here once, its private half in the plugin's
/// `SecretStore` (this device only, out of backups).
enum HcKey {
    static let secretName = "sshKey"

    /// The saved key, made and saved the first time.
    static func load(from secrets: any SecretStore) throws -> Curve25519.Signing.PrivateKey {
        if let raw = try secrets.read(secretName), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        try secrets.write(key.rawRepresentation, for: secretName)
        return key
    }

    /// One `authorized_keys` line: «ssh-ed25519 AAAAC3… VozKey».
    static func openSSH(_ key: Curve25519.Signing.PublicKey, comment: String = "VozKey") -> String {
        var blob = Data()
        func string(_ bytes: Data) {
            withUnsafeBytes(of: UInt32(bytes.count).bigEndian) { blob.append(contentsOf: $0) }
            blob.append(bytes)
        }
        string(Data("ssh-ed25519".utf8))
        string(key.rawRepresentation)
        return "ssh-ed25519 \(blob.base64EncodedString()) \(comment)"
    }
}

/// Trust on first use for the Mac's host key: the first key seen for a host and port is kept;
/// later, only that key is accepted.
struct HostKeyPins {
    nonisolated enum Verdict: Equatable {
        /// Seen before.
        case known
        /// First time for this host: it is kept.
        case new
        /// Another key than the one kept: refused.
        case changed
    }

    let secrets: any SecretStore

    static func name(host: String, port: Int) -> String { "hostKey.\(host.lowercased()):\(port)" }

    func pinned(host: String, port: Int) -> String? {
        (try? secrets.read(Self.name(host: host, port: port))).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) }
    }

    nonisolated static func verdict(presented: String, pinned: String?) -> Verdict {
        guard let pinned else { return .new }
        return pinned == presented ? .known : .changed
    }

    /// Keeps `key` when the host had none.
    func check(_ key: String, host: String, port: Int) throws -> Verdict {
        let verdict = Self.verdict(presented: key, pinned: pinned(host: host, port: port))
        if verdict == .new { try secrets.write(Data(key.utf8), for: Self.name(host: host, port: port)) }
        return verdict
    }

    /// «Olvidar huella»: the next connection trusts the Mac's key again.
    func forget(host: String, port: Int) throws { try secrets.delete(Self.name(host: host, port: port)) }
}
