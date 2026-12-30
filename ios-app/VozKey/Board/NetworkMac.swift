import CryptoKit
import Foundation
import Network
import Observation

/// The Mac por la red: VozKey's Mac app, found with Bonjour on the local network and reached
/// over TLS with the key of its pairing (docs/adr/0006). It speaks the board's bytes, so
/// `VozKeyLink` uses it as one more transport while no board is ready.
@Observable
final class NetworkMac {
    /// The Mac this iPhone paired with. Its link key is in the Keychain.
    struct Paired: Codable, Equatable, Sendable {
        var id: String
        var name: String
    }

    /// A Mac that advertises the service now.
    struct Found: Identifiable, Equatable {
        var id: String
        var name: String
        /// It shows a pairing code.
        var pairing: Bool
        var endpoint: NWEndpoint
    }

    enum State: Equatable {
        case unpaired
        /// Paired, the Mac not on the network (or its app off).
        case searching
        case connecting
        case connected
        /// The Mac refused this iPhone's key: it forgot it or paired another one.
        case rejected
    }

    private(set) var paired: Paired?
    private(set) var found: [Found] = []
    private(set) var connected = false
    private(set) var rejected = false
    private var connecting = false

    var state: State {
        if paired == nil { return .unpaired }
        if connected { return .connected }
        if rejected { return .rejected }
        return connecting ? .connecting : .searching
    }

    /// Every frame the Mac sends on the link, as it comes.
    @ObservationIgnored var onFrame: ((NetworkFrame) -> Void)?
    /// The link opened or closed.
    @ObservationIgnored var onConnection: ((Bool) -> Void)?

    private static let pairedKey = StorageKey<Paired?>("networkMac", default: nil)
    private static let secretName = "linkKey"
    private let storage: any SettingsStorage
    private let secrets: any SecretStore
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var channel: FrameChannel?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// The pairing screen is open: browse even when unpaired.
    @ObservationIgnored private var looking = false
    /// The last `status`, `targets` and `focus` the Mac sent, for `replay`.
    @ObservationIgnored private var last: [NetworkFrame.Kind: NetworkFrame] = [:]

    init(storage: any SettingsStorage = UserDefaultsStorage.app,
         secrets: any SecretStore = KeychainSecretStore(namespace: "networkMac")) {
        self.storage = storage
        self.secrets = secrets
        paired = storage[Self.pairedKey]
        if paired != nil, key == nil { paired = nil }
        updateBrowsing()
    }

    private var key: SymmetricKey? {
        (try? secrets.read(Self.secretName)).flatMap { $0 }.map { SymmetricKey(data: $0) }
    }

    /// Browses while the pairing screen is open, so a Mac showing a code appears.
    func look(_ on: Bool) {
        looking = on
        updateBrowsing()
    }

    func send(command data: Data) {
        guard connected else { return }
        channel?.send(NetworkFrame(kind: .command, payload: data))
    }

    /// Sends again, through `onFrame`, the last status, targets and focus: for a link that comes
    /// back to the Mac when the board goes.
    func replay() {
        for kind in [NetworkFrame.Kind.status, .targets, .focus] {
            if let frame = last[kind] { onFrame?(frame) }
        }
    }

    /// Pairs with a Mac that shows `code`; then keeps its link key and connects to it.
    func pair(_ mac: Found, code: String, phoneName: String) async throws {
        let mine = Curve25519.KeyAgreement.PrivateKey()
        let channel = FrameChannel(NWConnection(to: mac.endpoint, using: NetworkTrust.pairingParameters(code: code)))
        let answer: NetworkFrame = try await withCheckedThrowingContinuation { cont in
            var done = false
            func finish(_ result: Result<NetworkFrame, Error>) {
                guard !done else { return }
                done = true
                cont.resume(with: result)
            }
            channel.onEvent = { event in
                switch event {
                case .ready: channel.send(NetworkFrame(kind: .pair, payload: NetworkTrust.pairPayload(mine.publicKey, name: phoneName)))
                case .frame(let frame) where frame.kind == .pair: finish(.success(frame))
                case .frame: break
                case .closed(let rejected): finish(.failure(rejected ? NetworkMacError.wrongCode : NetworkMacError.noAnswer))
                }
            }
            channel.start()
            Task {
                try? await Task.sleep(for: .seconds(15))
                finish(.failure(NetworkMacError.noAnswer))
            }
        }
        channel.onEvent = nil
        channel.close()
        guard let (theirs, name) = NetworkTrust.parsePair(answer.payload) else { throw NetworkMacError.noAnswer }
        let key = try NetworkTrust.linkKey(mine: mine, theirs: theirs, code: code, phone: mine.publicKey, mac: theirs)
        try secrets.write(key.withUnsafeBytes { Data($0) }, for: Self.secretName)
        forgetConnection()
        paired = Paired(id: mac.id, name: name.isEmpty ? mac.name : name)
        storage[Self.pairedKey] = paired
        rejected = false
        updateBrowsing()
        connectIfFound()
    }

    /// Forgets the Mac and its key; the Mac keeps its side until it pairs again or forgets.
    func forget() {
        try? secrets.delete(Self.secretName)
        paired = nil
        storage[Self.pairedKey] = nil
        rejected = false
        forgetConnection()
        updateBrowsing()
    }

    /// Opens the link to `endpoint` with the paired key. Browsing calls it; tests call it
    /// with a local address.
    func connect(to endpoint: NWEndpoint) {
        guard let key, channel == nil else { return }
        let channel = FrameChannel(NWConnection(to: endpoint, using: NetworkTrust.linkParameters(key: key)))
        self.channel = channel
        connecting = true
        last = [:]
        channel.onEvent = { [weak self, weak channel] event in
            guard let self, let channel, channel === self.channel else { return }
            self.handle(event)
        }
        channel.start()
    }

    private func handle(_ event: FrameChannel.Event) {
        switch event {
        case .ready:
            connecting = false
            connected = true
            rejected = false
            onConnection?(true)
        case .frame(let frame):
            guard frame.kind != .pair else { return }
            if frame.kind != .data { last[frame.kind] = frame }
            onFrame?(frame)
        case .closed(let refused):
            let was = connected
            channel = nil
            connecting = false
            connected = false
            if refused { rejected = true }
            if was { onConnection?(false) }
            if !refused { scheduleRetry() }
        }
    }

    private func forgetConnection() {
        retry?.cancel()
        let was = connected
        channel?.onEvent = nil
        channel?.close()
        channel = nil
        connecting = false
        connected = false
        if was { onConnection?(false) }
    }

    private func scheduleRetry() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.connectIfFound()
        }
    }

    private func connectIfFound() {
        guard let paired, !rejected, channel == nil,
              let mac = found.first(where: { $0.id == paired.id && !$0.pairing }) else { return }
        connect(to: mac.endpoint)
    }

    /// Browse only when there is a Mac to find, so a board user never sees the local network prompt.
    private func updateBrowsing() {
        let wanted = paired != nil || looking
        if wanted, browser == nil {
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: NetworkTrust.serviceType, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                MainActor.assumeIsolated { self?.update(results) }
            }
            browser.start(queue: .main)
            self.browser = browser
        } else if !wanted, let browser {
            browser.cancel()
            self.browser = nil
            found = []
        }
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        found = results.compactMap { result in
            guard case .service(let name, _, _, _) = result.endpoint,
                  case .bonjour(let txt) = result.metadata,
                  let id = txt[NetworkTrust.macIDKey] else { return nil }
            return Found(id: id, name: name, pairing: txt[NetworkTrust.pairingKey] == "1", endpoint: result.endpoint)
        }
        .sorted { $0.name < $1.name }
        // A Mac that shows up again (or stops pairing) may take this iPhone's key again.
        if let paired, found.contains(where: { $0.id == paired.id && !$0.pairing }) { rejected = false }
        connectIfFound()
    }
}

/// Why pairing with the Mac por la red failed; the interface words it.
enum NetworkMacError: Error, Equatable {
    case wrongCode, noAnswer
}
