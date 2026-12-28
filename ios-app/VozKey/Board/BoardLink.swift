import Foundation

/// The writes a runner makes to the board. `VozKeyLink` sends them over Bluetooth or to the
/// Placa simulada; tests pass a fake that records them.
protocol BoardSender: AnyObject {
    /// A board, real or the Placa simulada, takes writes now. Without one, dictation is copied instead.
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
