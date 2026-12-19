import Foundation

/// Choosing the active target and following it until it is usable: the board confirms it in
/// `status`, and a sleeping slot then has to connect. While this runs, no other target can be
/// chosen.
@MainActor @Observable
final class TargetSwitch {
    enum Phase: Equatable {
        case idle
        /// Sent; waiting for the board to report `id` as active.
        case switching(UInt8)
        /// Active, but asleep: waiting for it to connect.
        case waking(UInt8)
        case failed(String)
        /// The board did not report the new target in time.
        case noAnswer
        /// Chosen, but it did not connect within the wake window.
        case didNotWake(UInt8)
    }

    /// What the board reports right now.
    struct Board {
        var active: UInt8?
        /// Whether the target is connected; nil for broadcast.
        var connected: Bool?
    }

    private(set) var phase: Phase = .idle
    private let confirmTimeout: Duration
    private let wakeTimeout: Duration
    private let poll: Duration

    init(confirmTimeout: Duration = .seconds(4), wakeTimeout: Duration = .seconds(15),
         poll: Duration = .milliseconds(100)) {
        self.confirmTimeout = confirmTimeout
        self.wakeTimeout = wakeTimeout
        self.poll = poll
    }

    var isBusy: Bool {
        switch phase {
        case .switching, .waking: true
        default: false
        }
    }

    /// The target being switched to or woken, for its row to show progress.
    var pending: UInt8? {
        switch phase {
        case .switching(let id), .waking(let id): id
        default: nil
        }
    }

    func choose(_ id: UInt8, link: any BoardSender, board: () -> Board) async {
        guard !isBusy else { return }
        phase = .switching(id)
        do {
            try await link.send(command: VozKeyProtocol.setTarget(id))
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        guard await wait(confirmTimeout, until: { board().active == id }) else {
            phase = .noAnswer
            return
        }
        guard board().connected == false else {
            phase = .idle
            return
        }
        phase = .waking(id)
        phase = await wait(wakeTimeout, until: { board().connected == true }) ? .idle : .didNotWake(id)
    }

    /// True once `done` holds, false after `timeout`.
    private func wait(_ timeout: Duration, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if done() { return true }
            try? await Task.sleep(for: poll)
        }
        return done()
    }
}
