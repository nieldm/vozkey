import Foundation

extension VozKeyLink {
    /// The target a Botón de mando goes to: the active one when it is a single computer, else nil.
    var mandoSlot: UInt8? {
        guard let active = status?.activeTarget, VozKeyProtocol.isSingleTarget(active) else { return nil }
        return active
    }
}

enum MandoError: LocalizedError, Equatable {
    case noComputer

    var errorDescription: String? { String(localized: "Elige un ordenador para el mando") }
}

/// Drives the Mando on one slot: buttons held under fingers, sticks and triggers. Every change
/// goes out as the whole state, and while anything is off neutral the state repeats, because the
/// board releases everything after 500 ms without MANDO (docs/protocol.md).
@MainActor
final class MandoRunner {
    static let shared = MandoRunner()

    private(set) var state = MandoState()
    private var slot: UInt8 = 0
    private var link: (any BoardSender)?
    private var repeating: Task<Void, Never>?
    private let repeatInterval: Duration

    init(repeatInterval: Duration = .milliseconds(200)) {
        self.repeatInterval = repeatInterval
    }

    var held: Set<MandoButton> { state.held }

    func press(_ button: MandoButton, slot: UInt8, link: any BoardSender) {
        update(slot: slot, link: link) { $0.held.insert(button) }
    }

    func release(_ button: MandoButton, link: any BoardSender) {
        guard state.held.contains(button) else { return }
        update(slot: slot, link: link) { $0.held.remove(button) }
    }

    /// Changes sticks or triggers, or anything else in the state, on `slot`.
    func update(slot: UInt8, link: any BoardSender, _ change: (inout MandoState) -> Void) {
        if slot != self.slot { state = MandoState() } // the board releases the old slot itself
        self.slot = slot
        self.link = link
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        send()
        if state.isNeutral { stopRepeating() } else { startRepeating() }
    }

    /// Press, then release: a Mando button said rather than held under a finger.
    func tap(_ button: MandoButton, slot: UInt8, link: any BoardSender) async {
        press(button, slot: slot, link: link)
        try? await Task.sleep(for: .milliseconds(100))
        release(button, link: link)
    }

    /// Plays `steps` on `slot`, then releases everything; stops early when the task is cancelled.
    func sweep(slot: UInt8, link: any BoardSender, steps: [MandoSweep.Step] = MandoSweep.steps) async {
        for step in steps {
            guard !Task.isCancelled else { break }
            update(slot: slot, link: link) { $0 = step.state }
            try? await Task.sleep(for: step.hold)
        }
        releaseAll(link: link)
    }

    func releaseAll(link: any BoardSender) {
        stopRepeating()
        guard !state.isNeutral else { return }
        state = MandoState()
        self.link = link
        send()
    }

    private func send() {
        link?.sendLatest(command: VozKeyProtocol.mando(slot: slot, state: state))
    }

    private func startRepeating() {
        guard repeating == nil else { return }
        repeating = Task { [weak self, repeatInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: repeatInterval)
                guard let self, !Task.isCancelled, !state.isNeutral else { return }
                send()
            }
        }
    }

    private func stopRepeating() {
        repeating?.cancel()
        repeating = nil
    }
}
