import Foundation

extension VozKeyProtocol {
    /// Where a Botón de mando goes: `active`, when it is one computer with the Mando on.
    static func mandoSlot(active: UInt8?, targets: [Target]) throws -> UInt8 {
        guard let active, isSingleTarget(active) else { throw MandoError.noComputer }
        if active == networkMacTarget { throw MandoError.noBoard }
        if targets.first(where: { $0.id == active })?.mandoOff == true { throw MandoError.mandoOff }
        return active
    }
}

extension BoardLink {
    /// The target a Botón de mando goes to, or nil: see `VozKeyProtocol.mandoSlot`.
    var mandoSlot: UInt8? { try? VozKeyProtocol.mandoSlot(active: status?.activeTarget, targets: targets) }
}

enum MandoError: LocalizedError, Equatable {
    case noComputer
    case mandoOff
    /// The Mac por la red: the Mando is a device the board shows the computer.
    case noBoard

    var errorDescription: String? {
        switch self {
        case .noComputer: String(localized: "Elige un ordenador para el mando")
        case .mandoOff: String(localized: "El Mando está apagado en este ordenador")
        case .noBoard: String(localized: "El Mac por la red no tiene Mando: el Mando llega a través de la placa VozKey")
        }
    }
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
