import Foundation

/// The Paso where an Atajo stopped, and why.
struct PasoFailure: LocalizedError {
    let index: Int
    let paso: Paso
    let reason: String
    /// Worked out here: `errorDescription` cannot reach the main actor, where `Paso.display` lives.
    private let message: String

    @MainActor init(index: Int, paso: Paso, reason: String) {
        self.index = index
        self.paso = paso
        self.reason = reason
        message = String(localized: "Paso \(index + 1) (\(paso.display)): \(reason)")
    }

    var errorDescription: String? { message }
}

/// An Atajo that, through a pad Paso, launches itself.
struct ShortcutLoop: LocalizedError {
    var errorDescription: String? { String(localized: "El atajo se lanza a sí mismo") }
}

extension CommandRunner {
    /// Runs an Atajo's Pasos in order, those of the active target's variant. The dictated `text` goes
    /// at the dictated Paso, or first when there is none. Stops at the first Paso that fails and throws
    /// `PasoFailure`; `perform` logs it to the Historial. A «cambiar a» Paso sends the Pasos after it
    /// to its Ordenador and never switches back.
    func press(_ shortcut: Shortcut, text: String) async throws {
        var active = current().active ?? VozKeyProtocol.broadcastTarget
        if let mando = shortcut.mando { return try await tap(mando, on: active, text: text) }
        guard !runningShortcuts.contains(shortcut.id) else { throw ShortcutLoop() }
        runningShortcuts.append(shortcut.id)
        defer { runningShortcuts.removeLast() }
        let plan = shortcut.steps(for: active)
        var pending = text
        if !plan.contains(.dictated), !pending.isEmpty {
            try await sendDictated(pending)
            pending = ""
        }
        for (i, paso) in plan.enumerated() {
            let failure: String?
            do {
                switch paso {
                case .dictated:
                    if !pending.isEmpty { try await sendDictated(pending) }
                    pending = ""
                    failure = nil
                case .keys(let keys):
                    needsSpace = false
                    try await press(keys, at: i, of: shortcut, planCount: plan.count, active: active)
                    failure = nil
                default:
                    failure = try await run(paso, active: &active)
                }
            } catch {
                throw PasoFailure(index: i, paso: paso, reason: error.localizedDescription)
            }
            if let failure { throw PasoFailure(index: i, paso: paso, reason: failure) }
        }
    }

    /// A Paso other than keys or the dictated text. Returns why it did nothing.
    private func run(_ paso: Paso, active: inout UInt8) async throws -> String? {
        needsSpace = false
        switch paso {
        case .keys, .dictated:
            return nil
        case .text(let fixed):
            // Typed as written: no post-processing, abbreviations or automatic space.
            if !fixed.isEmpty { try await link.send(text: fixed) }
            return nil
        case .pad(.mando(let button)):
            let slot = try VozKeyProtocol.mandoSlot(active: active, targets: current().targets)
            await MandoRunner.shared.tap(button, slot: slot, link: link)
            return nil
        case .pad(let action):
            return try await PadRunner.perform(action, link: link, runner: self)
        case .command(.shortcut(let inner)):
            try await press(inner, text: "")
            return nil
        case .command(let command):
            let failure = try await run(command)
            if failure == nil, case .switchTo(let spoken) = command, let id = VoiceCommand.resolve(spoken, in: current().targets) {
                active = id
            }
            return failure
        case .wait(let seconds):
            try await Task.sleep(for: .seconds(min(max(seconds, 0), Paso.maxWait)))
            return nil
        }
    }

    /// One target: the keys, following the active selection (so a sleeping target wakes). Broadcast:
    /// each connected slot gets the keys of its own variant at the same place, when it has one.
    private func press(_ keys: [KeyCombo], at index: Int, of shortcut: Shortcut, planCount: Int, active: UInt8) async throws {
        guard active == VozKeyProtocol.broadcastTarget else {
            return try await PadRunner.press(keys, target: VozKeyProtocol.broadcastTarget, link: link)
        }
        for slot in current().targets.filter(\.connected).map(\.id) {
            let own = shortcut.steps(for: slot)
            guard own.count == planCount else {
                try await PadRunner.press(keys, target: slot, link: link)
                continue
            }
            if case .keys(let mine) = own[index] { try await PadRunner.press(mine, target: slot, link: link) }
        }
    }

    /// An Atajo de mando: the text heard before it, then a tap of its button on one computer.
    private func tap(_ mando: MandoButton, on active: UInt8, text: String) async throws {
        let slot = try VozKeyProtocol.mandoSlot(active: active, targets: current().targets)
        if !text.isEmpty { try await sendDictated(text) }
        needsSpace = false
        await MandoRunner.shared.tap(mando, slot: slot, link: link)
    }
}
