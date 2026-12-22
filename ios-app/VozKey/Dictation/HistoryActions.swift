import Foundation
import Observation

/// What the actions of one Historial entry are doing: each shows running, done for a moment, or
/// why it failed, and one that is running cannot start again.
@MainActor @Observable
final class HistoryActions {
    enum Action: Hashable {
        case resend
        case sendTo(UInt8)
        case repeatCommand
    }

    enum Phase: Equatable {
        case running
        case done
        case failed(String)
    }

    private(set) var phases: [Action: Phase] = [:]
    private let doneFor: Duration

    init(doneFor: Duration = .seconds(2)) { self.doneFor = doneFor }

    func phase(_ action: Action) -> Phase? { phases[action] }

    /// True while any send runs: they share the board, so only one goes at a time.
    var isBusy: Bool { phases.values.contains(.running) }

    /// Runs `work` unless a send is already running. Returns false when it did not start.
    @discardableResult
    func run(_ action: Action, _ work: @escaping () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        phases[action] = .running
        do {
            try await work()
            phases[action] = .done
            let doneFor = doneFor
            Task { [weak self] in
                try? await Task.sleep(for: doneFor)
                if self?.phases[action] == .done { self?.phases[action] = nil }
            }
        } catch {
            phases[action] = .failed(error.localizedDescription)
        }
        return true
    }

    /// Types `text` on `target` and then chooses `active` again: TEXT always follows the active target.
    static func send(_ text: String, to target: UInt8?, active: UInt8?, on board: BoardSender) async throws {
        guard let target, target != active else { return try await board.send(text: text) }
        try await board.send(command: VozKeyProtocol.setTarget(target))
        do {
            try await board.send(text: text)
        } catch {
            if let active { try? await board.send(command: VozKeyProtocol.setTarget(active)) }
            throw error
        }
        if let active { try await board.send(command: VozKeyProtocol.setTarget(active)) }
    }
}
