import CryptoKit
import Foundation
import Network

// The Mac app compiles this file too (desktop/mac/project.yml): both ends share one channel.

/// How the iPhone and the Mac por la red trust each other (docs/adr/0006). Every connection is
/// TLS with a pre-shared key, so a peer without the key never gets past the handshake. Pairing
/// uses a key derived from the Mac's code; inside it both sides swap X25519 keys and keep the
/// link key, which a code read off a recorded pairing does not reveal.
nonisolated enum NetworkTrust {
    static let serviceType = "_vozkey._tcp"
    /// TXT record: the Mac's id, and `pair=1` while it shows a code.
    static let macIDKey = "id"
    static let pairingKey = "pair"
    static let codeLength = 6

    /// The paired link: TLS with the key kept in both Keychains.
    static func linkParameters(key: SymmetricKey) -> NWParameters {
        parameters(key: key, identity: "vozkey")
    }

    /// A pairing connection: TLS with a key from the code. A wrong code fails the handshake.
    static func pairingParameters(code: String) -> NWParameters {
        let key = HMAC<SHA256>.authenticationCode(for: Data("VozKey pairing".utf8), using: SymmetricKey(data: Data(code.utf8)))
        return parameters(key: SymmetricKey(data: Data(key)), identity: "vozkey-pair")
    }

    private static func parameters(key: SymmetricKey, identity: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let psk = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let id = Data(identity.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, psk as __DispatchData, id as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
                                                    tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        return NWParameters(tls: tls, tcp: tcp)
    }

    static func newCode() -> String {
        String((0..<codeLength).map { _ in "0123456789".randomElement()! })
    }

    /// A `pair` frame's payload: the public key, then the name.
    static func pairPayload(_ key: Curve25519.KeyAgreement.PublicKey, name: String) -> Data {
        key.rawRepresentation + Data(name.utf8)
    }

    static func parsePair(_ payload: Data) -> (key: Curve25519.KeyAgreement.PublicKey, name: String)? {
        guard payload.count >= 32,
              let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: payload.prefix(32)) else { return nil }
        return (key, String(decoding: payload.dropFirst(32), as: UTF8.self))
    }

    /// The link key: HKDF over the X25519 secret, salted with the code and bound to both public keys.
    static func linkKey(mine: Curve25519.KeyAgreement.PrivateKey, theirs: Curve25519.KeyAgreement.PublicKey,
                        code: String, phone: Curve25519.KeyAgreement.PublicKey,
                        mac: Curve25519.KeyAgreement.PublicKey) throws -> SymmetricKey {
        let secret = try mine.sharedSecretFromKeyAgreement(with: theirs)
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(code.utf8),
                                              sharedInfo: Data("VozKey link".utf8) + phone.rawRepresentation + mac.rawRepresentation,
                                              outputByteCount: 32)
    }
}

/// A TLS connection that carries `NetworkFrame`s, on the main queue. It reports `closed` once.
final class FrameChannel {
    enum Event {
        case ready
        case frame(NetworkFrame)
        /// `rejected`: the TLS handshake failed, so the peer has another key (or code).
        case closed(rejected: Bool)
    }

    let connection: NWConnection
    var onEvent: ((Event) -> Void)?
    private var reader = FrameReader()
    private var closed = false

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.changed(state) }
        }
        connection.start(queue: .main)
    }

    func send(_ frame: NetworkFrame) {
        connection.send(content: frame.encoded, completion: .contentProcessed { _ in })
    }

    func close() { finish(rejected: false) }

    private func changed(_ state: NWConnection.State) {
        switch state {
        case .ready:
            onEvent?(.ready)
            receive()
        case .failed(let error), .waiting(let error):
            // Waiting retries on its own; the owner retries instead, and a TLS failure is final.
            finish(rejected: Self.isTLS(error))
        case .cancelled:
            finish(rejected: false)
        default:
            break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            MainActor.assumeIsolated { self?.received(data, done: done || error != nil) }
        }
    }

    private func received(_ data: Data?, done: Bool) {
        guard !closed else { return }
        if let data {
            do {
                for frame in try reader.feed(data) {
                    onEvent?(.frame(frame))
                    if closed { return }
                }
            } catch {
                return finish(rejected: false)
            }
        }
        if done { finish(rejected: false) } else { receive() }
    }

    private func finish(rejected: Bool) {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onEvent?(.closed(rejected: rejected))
    }

    private static func isTLS(_ error: NWError) -> Bool {
        if case .tls = error { return true }
        return false
    }
}
