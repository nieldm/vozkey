import Foundation

/// Holds Mando buttons down on one slot. While anything is held it repeats the state, because
/// the board releases everything after 500 ms without MANDO (docs/protocol.md).
@MainActor
final class MandoRunner {
    static let shared = MandoRunner()

    private(set) var held: Set<MandoButton> = []
    private var slot: UInt8 = 0
    private var link: (any BoardSender)?
    private var repeating: Task<Void, Never>?
    private let repeatInterval: Duration

    init(repeatInterval: Duration = .milliseconds(200)) {
        self.repeatInterval = repeatInterval
    }

    func press(_ button: MandoButton, slot: UInt8, link: any BoardSender) async {
        if slot != self.slot { held = [] } // the board releases the old slot itself
        self.slot = slot
        self.link = link
        held.insert(button)
        await send()
        startRepeating()
    }

    func release(_ button: MandoButton, link: any BoardSender) async {
        guard held.remove(button) != nil else { return }
        self.link = link
        await send()
        if held.isEmpty { stopRepeating() }
    }

    func releaseAll(link: any BoardSender) async {
        stopRepeating()
        guard !held.isEmpty else { return }
        held = []
        self.link = link
        await send()
    }

    private func send() async {
        try? await link?.send(command: VozKeyProtocol.mando(slot: slot, held: held))
    }

    private func startRepeating() {
        guard repeating == nil else { return }
        repeating = Task { [weak self, repeatInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: repeatInterval)
                guard let self, !Task.isCancelled, !held.isEmpty else { return }
                await send()
            }
        }
    }

    private func stopRepeating() {
        repeating?.cancel()
        repeating = nil
    }
}
