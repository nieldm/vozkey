import Foundation

/// The writes a runner makes to the board. `VozKeyLink` sends them over Bluetooth or to the
/// Placa simulada; tests pass a fake that records them.
protocol BoardSender: AnyObject {
    /// A board, real or the Placa simulada, or the Mac por la red takes writes now. Without one,
    /// dictation is copied instead.
    var hasBoard: Bool { get }
    func send(text: String) async throws
    /// Like `send(text:)`, but returns only once the board has typed all of it: for a write that
    /// must not reach the board before the text is typed (chat mode back on after a Credencial).
    func sendTyped(text: String) async throws
    func send(key: VozKeyProtocol.SpecialKey) async throws
    func send(command data: Data) async throws
    /// A write that only matters as the latest of its kind (MANDO): sent without response,
    /// and a newer one replaces any still waiting. Dropped when not connected.
    func sendLatest(command data: Data)
}

extension BoardSender {
    var hasBoard: Bool { true }
    func sendTyped(text: String) async throws { try await send(text: text) }
}

/// The link to the board as features see it, whatever stands behind it: the board over
/// Bluetooth, the Placa simulada or the Mac por la red (`VozKeyLink`). Only the composition root
/// names the concrete link.
/// Implementations are `@Observable`, so views that read these members redraw when they change.
protocol BoardLink: BoardSender {
    // The connection.
    var state: BoardLinkState { get }
    var lastError: BoardLinkError? { get }
    /// A write is on its way.
    var sending: Bool { get }

    // What the board notifies. Never edited locally.
    var status: VozKeyProtocol.Status? { get }
    var targets: [VozKeyProtocol.Target] { get }
    /// Raw `status` value on every notification (push-to-talk prototype).
    var onStatus: ((Data) -> Void)? { get set }

    // What each target's desktop client reports, by slot.
    var clients: [UInt8: ClientState] { get }
    var focus: [UInt8: String] { get }
    /// When each target's latest complete app list arrived, and its latest broken one.
    var appsReceived: [UInt8: Date] { get }
    var appsBroken: [UInt8: Date] { get }

    // The Placa simulada.
    /// Switches between the real board and the Placa simulada, and remembers the choice.
    var simulated: Bool { get set }
    /// The Placa simulada while it stands in for the board; nil otherwise.
    var simulator: SimulatedBoard? { get }
    func clearSimulatorLog()

    /// The Mac por la red: its pairing and connection. It stands in while no board is ready.
    var networkMac: NetworkMac? { get }
}

extension BoardLink {
    var networkMac: NetworkMac? { nil }

    /// What the link reaches is the Mac por la red, which has one target and no board.
    var onNetworkMac: Bool { targets.contains(where: \.isNetworkMac) }

    /// The app in front on a target: its client's focus, which stays current; the app list
    /// only comes when asked for, so it is the fallback.
    func appInFront(slot: UInt8) -> String? {
        focus[slot] ?? clients[slot]?.apps.first(where: \.active)?.name
    }

    /// The app in front on the active target (the first known one when it is every target).
    var activeFocus: String? {
        guard let active = status?.activeTarget else { return nil }
        if active == VozKeyProtocol.broadcastTarget {
            return targets.lazy.compactMap { self.appInFront(slot: $0.id) }.first
        }
        return appInFront(slot: active)
    }
}

/// Where the link to the board stands.
enum BoardLinkState: Equatable {
    case bluetoothOff
    case searching
    case connecting
    case ready
}

/// What went wrong on the link; the interface words it (Features).
enum BoardLinkError: Error, Equatable {
    case notConnected, busy, typingTimeout, noService, noCommand, invalidResponse
    /// An error from Core Bluetooth, already in the system's language.
    case system(String)
}
