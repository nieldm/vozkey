import CryptoKit
import Foundation
import Network
import Observation
import Security

/// The Mac's side of the Mac por la red (docs/adr/0006): a Bonjour service the paired iPhone
/// reaches over TLS with their shared key. Only that link hands commands on; a pairing connection
/// only swaps keys, and a peer with another key never gets past the handshake.
@Observable
final class NetworkServer {
    enum Phase: Equatable {
        case off
        /// No iPhone paired: nothing listens.
        case unpaired
        case waiting
        case connected
        /// Shows `code` for an iPhone to type.
        case pairing(code: String)
    }

    private(set) var phase: Phase = .off
    /// The paired iPhone's name.
    private(set) var phone: String?
    private(set) var lastError: String?
    /// The listener's port once it listens (tests connect to it directly).
    private(set) var port: NWEndpoint.Port?
    var connected: Bool { phase == .connected }

    /// The off switch: nothing listens while it is off.
    var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "networkEnabled")
            restart()
        }
    }

    /// A `command` write from the paired iPhone.
    @ObservationIgnored var onCommand: ((Data) -> Void)?
    /// The paired iPhone connected: send it the state.
    @ObservationIgnored var onConnected: (() -> Void)?

    static let pairingSeconds = 120
    static let maxWrongCodes = 3

    let macID: String
    private let macName: String
    private let keys: any LinkKeyStore
    private let defaults: UserDefaults
    private let advertise: Bool
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var link: FrameChannel?
    /// Accepted connections, kept until they close: a link until its handshake ends, a pairing all along.
    @ObservationIgnored private var accepted: [FrameChannel] = []
    @ObservationIgnored private var wrongCodes = 0
    @ObservationIgnored private var pairingEnds: Task<Void, Never>?

    init(keys: any LinkKeyStore = KeychainLinkKeys(), defaults: UserDefaults = .standard,
         name: String = Host.current().localizedName ?? "Mac", advertise: Bool = true) {
        self.keys = keys
        self.defaults = defaults
        self.advertise = advertise
        macName = name
        if let id = defaults.string(forKey: "networkMacID") {
            macID = id
        } else {
            macID = UUID().uuidString
            defaults.set(macID, forKey: "networkMacID")
        }
        enabled = defaults.object(forKey: "networkEnabled") as? Bool ?? true
        phone = keys.load()?.phone
        restart()
    }

    func send(_ kind: NetworkFrame.Kind, _ payload: Data) {
        guard connected else { return }
        link?.send(NetworkFrame(kind: kind, payload: payload))
    }

    /// Shows a code for `pairingSeconds`; the iPhone that types it replaces the paired one.
    func startPairing() {
        guard enabled else { return }
        lastError = nil
        wrongCodes = 0
        listen(.pairing(code: NetworkTrust.newCode()))
        pairingEnds?.cancel()
        pairingEnds = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.pairingSeconds))
            guard !Task.isCancelled else { return }
            self?.restart()
        }
    }

    func cancelPairing() { restart() }

    /// Forgets the paired iPhone and its key, and closes its link.
    func forget() {
        keys.clear()
        phone = nil
        restart()
    }

    /// Listens for the paired iPhone, if there is one and the switch is on.
    private func restart() {
        pairingEnds?.cancel()
        accepted.forEach { $0.close() }
        accepted = []
        guard enabled else { return listen(.off) }
        listen(keys.load() == nil ? .unpaired : .waiting)
    }

    private func listen(_ new: Phase) {
        listener?.cancel()
        listener = nil
        port = nil
        closeLink()
        phase = new
        let parameters: NWParameters
        switch new {
        case .off, .unpaired, .connected: return
        case .waiting:
            guard let key = keys.load()?.key else { phase = .unpaired; return }
            parameters = NetworkTrust.linkParameters(key: key)
        case .pairing(let code):
            parameters = NetworkTrust.pairingParameters(code: code)
        }
        do {
            let listener = try NWListener(using: parameters, on: .any)
            if advertise {
                var txt = NWTXTRecord()
                txt[NetworkTrust.macIDKey] = macID
                if case .pairing = new { txt[NetworkTrust.pairingKey] = "1" }
                listener.service = NWListener.Service(type: NetworkTrust.serviceType, txtRecord: txt)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated { self?.listenerChanged(state, listener) }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection, pairing: new) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            lastError = "No se pudo escuchar en la red: \(error.localizedDescription)"
        }
    }

    private func listenerChanged(_ state: NWListener.State, _ which: NWListener?) {
        guard let which, which === listener else { return }
        switch state {
        case .ready: port = which.port
        case .failed(let error): lastError = "La red falló: \(error.localizedDescription)"
        default: break
        }
    }

    private func accept(_ connection: NWConnection, pairing: Phase) {
        let channel = FrameChannel(connection)
        accepted.append(channel)
        if case .pairing(let code) = pairing {
            channel.onEvent = { [weak self, weak channel] event in
                guard let self, let channel else { return }
                self.pairingEvent(event, on: channel, code: code)
            }
        } else {
            channel.onEvent = { [weak self, weak channel] event in
                guard let self, let channel else { return }
                self.linkEvent(event, on: channel)
            }
        }
        channel.start()
    }

    // MARK: Pairing

    private func pairingEvent(_ event: FrameChannel.Event, on channel: FrameChannel, code: String) {
        switch event {
        case .ready: break // the iPhone speaks first
        case .frame(let frame):
            guard frame.kind == .pair, case .pairing = phase, let (theirs, name) = NetworkTrust.parsePair(frame.payload) else {
                return channel.close()
            }
            let mine = Curve25519.KeyAgreement.PrivateKey()
            guard let key = try? NetworkTrust.linkKey(mine: mine, theirs: theirs, code: code, phone: theirs, mac: mine.publicKey)
            else { return channel.close() }
            // The iPhone closes it once it has the answer.
            channel.send(NetworkFrame(kind: .pair, payload: NetworkTrust.pairPayload(mine.publicKey, name: macName)))
            keys.save(key, phone: name)
            phone = name
            pairingEnds?.cancel()
            listen(.waiting)
        case .closed(let rejected):
            accepted.removeAll { $0 === channel }
            guard rejected, case .pairing = phase else { return }
            wrongCodes += 1
            if wrongCodes >= Self.maxWrongCodes {
                restart()
                lastError = "Código incorrecto \(Self.maxWrongCodes) veces: vuelve a pulsar «Emparejar iPhone»"
            }
        }
    }

    // MARK: The link

    private func linkEvent(_ event: FrameChannel.Event, on channel: FrameChannel) {
        switch event {
        case .ready:
            // One iPhone: a new link (the same one coming back) replaces the old.
            if let old = link, old !== channel { old.onEvent = nil; old.close() }
            accepted.removeAll { $0 === channel }
            link = channel
            phase = .connected
            lastError = nil
            onConnected?()
        case .frame(let frame):
            guard channel === link, frame.kind == .command else { return }
            onCommand?(frame.payload)
        case .closed:
            accepted.removeAll { $0 === channel }
            guard channel === link else { return }
            link = nil
            if phase == .connected { phase = .waiting }
        }
    }

    private func closeLink() {
        link?.onEvent = nil
        link?.close()
        link = nil
        if phase == .connected { phase = .waiting }
    }
}

/// Where the Mac keeps the link key and the paired iPhone's name.
protocol LinkKeyStore: AnyObject {
    func load() -> (key: SymmetricKey, phone: String)?
    func save(_ key: SymmetricKey, phone: String)
    func clear()
}

/// The key in the Keychain, this Mac only; the iPhone's name beside it.
final class KeychainLinkKeys: LinkKeyStore {
    private let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                        kSecAttrService as String: "VozKey.networkMac",
                                        kSecAttrAccount as String: "linkKey"]

    func load() -> (key: SymmetricKey, phone: String)? {
        var result: AnyObject?
        let found = SecItemCopyMatching(query.merging([kSecReturnData as String: true, kSecReturnAttributes as String: true]) { $1 }
            as CFDictionary, &result)
        guard found == errSecSuccess, let item = result as? [String: Any], let data = item[kSecValueData as String] as? Data
        else { return nil }
        return (SymmetricKey(data: data), item[kSecAttrLabel as String] as? String ?? "iPhone")
    }

    func save(_ key: SymmetricKey, phone: String) {
        clear()
        let item = query.merging([kSecValueData as String: key.withUnsafeBytes { Data($0) },
                                  kSecAttrLabel as String: phone,
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
    }

    func clear() { SecItemDelete(query as CFDictionary) }
}
