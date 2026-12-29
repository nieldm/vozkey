import Citadel
import CryptoKit
import Foundation
import NIOCore
import NIOSSH

/// The Mac that runs herdr-core: a LAN or Tailscale name, the account and the SSH port.
struct HcEndpoint: Equatable, Sendable {
    var host: String
    var user: String
    var port: Int
}

/// `hc connect` on the Mac over SSH. It opens a shell without a terminal and replaces it with
/// `hc connect`, whose stdin and stdout then carry the JSON lines. `hc` is looked for where its
/// installer and Homebrew put it, since a non-interactive shell may not have it in its PATH.
final class SSHLineStream: HcLineStream {
    nonisolated static let command = #"exec env PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" hc connect"#

    let lines: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private let client: Unchecked<SSHClient>
    private let writer = Locked<TTYStdinWriter?>(nil)
    private var session: Task<Void, Never>?

    private init(client: SSHClient) {
        self.client = Unchecked(value: client)
        (lines, continuation) = AsyncThrowingStream.makeStream()
    }

    /// Connects, checks the host key against `pinned` (none: any key, reported back to be kept)
    /// and starts `hc connect`.
    static func open(_ endpoint: HcEndpoint, key: Curve25519.Signing.PrivateKey,
                     pinned: String?) async throws -> (stream: SSHLineStream, hostKey: String) {
        let validator = PinnedHostKey(pinned: pinned)
        let client: Unchecked<SSHClient>
        do {
            client = try await connect(endpoint, key: Unchecked(value: key), validator: validator)
        } catch {
            if validator.refused { throw HcError.hostKeyChanged }
            throw error
        }
        let stream = SSHLineStream(client: client.value)
        try await stream.start()
        return (stream, validator.presented ?? "")
    }

    func send(_ line: String) async throws {
        guard let writer = writer.value else { throw HcError.closed }
        try await Self.write(Unchecked(value: writer), line + "\n")
    }

    func close() {
        session?.cancel()
        continuation.finish()
        let client = client
        Task { await Self.disconnect(client) }
    }

    private func start() async throws {
        let client = client, writer = writer, continuation = continuation
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            session = Task {
                await Self.run(client, writer: writer, continuation: continuation, ready: ready)
            }
        }
    }

    nonisolated private static func connect(_ endpoint: HcEndpoint, key: Unchecked<Curve25519.Signing.PrivateKey>,
                                            validator: PinnedHostKey) async throws -> Unchecked<SSHClient> {
        Unchecked(value: try await SSHClient.connect(host: endpoint.host, port: endpoint.port,
                                                     authenticationMethod: .ed25519(username: endpoint.user, privateKey: key.value),
                                                     hostKeyValidator: .custom(validator), reconnect: .never,
                                                     connectTimeout: .seconds(8)))
    }

    nonisolated private static func write(_ writer: Unchecked<TTYStdinWriter>, _ text: String) async throws {
        try await writer.value.write(ByteBuffer(string: text))
    }

    nonisolated private static func disconnect(_ client: Unchecked<SSHClient>) async { try? await client.value.close() }

    /// The shell session: `hc connect` started, then its stdout cut into lines until it ends.
    nonisolated private static func run(_ client: Unchecked<SSHClient>, writer: Locked<TTYStdinWriter?>,
                                        continuation: AsyncThrowingStream<String, Error>.Continuation,
                                        ready: CheckedContinuation<Void, Error>) async {
        let started = Locked(false)
        do {
            try await client.value.withTTY { inbound, outbound in
                try await outbound.write(ByteBuffer(string: command + "\n"))
                writer.value = outbound
                started.value = true
                ready.resume()
                var splitter = LineSplitter()
                for try await output in inbound {
                    guard case .stdout(let buffer) = output else { continue }
                    for line in splitter.append(Data(buffer.readableBytesView)) { continuation.yield(line) }
                }
            }
            continuation.finish()
        } catch {
            if !started.value { ready.resume(throwing: error) }
            continuation.finish(throwing: error)
        }
        writer.value = nil
    }
}

/// A value Citadel's types need to cross from the main actor to its event loop and back.
private nonisolated struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}

/// A value shared between the main actor and the SSH session, behind a lock.
private nonisolated final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// Accepts the pinned host key only, or any key when none is pinned, and remembers the one presented.
private nonisolated final class PinnedHostKey: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let pinned: String?
    private let lock = NSLock()
    private var seen: String?
    private var wasRefused = false

    init(pinned: String?) { self.pinned = pinned }

    var presented: String? { lock.withLock { seen } }
    var refused: Bool { lock.withLock { wasRefused } }

    nonisolated func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let key = String(openSSHPublicKey: hostKey)
        let verdict = HostKeyPins.verdict(presented: key, pinned: pinned)
        lock.withLock {
            seen = key
            wasRefused = verdict == .changed
        }
        if verdict == .changed {
            validationCompletePromise.fail(HcError.hostKeyChanged)
        } else {
            validationCompletePromise.succeed(())
        }
    }
}

extension HcPlugin {
    /// SSH with this iPhone's key; the Mac's host key is trusted the first time and pinned.
    static func ssh(_ endpoint: HcEndpoint, _ secrets: any SecretStore) async throws -> any HcLineStream {
        let pins = HostKeyPins(secrets: secrets)
        let key = try HcKey.load(from: secrets)
        let (stream, hostKey) = try await SSHLineStream.open(endpoint, key: key, pinned: pins.pinned(host: endpoint.host, port: endpoint.port))
        guard try pins.check(hostKey, host: endpoint.host, port: endpoint.port) != .changed else {
            stream.close()
            throw HcError.hostKeyChanged
        }
        return stream
    }
}
