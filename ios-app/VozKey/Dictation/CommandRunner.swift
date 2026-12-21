import Foundation
import Observation

/// Sends dictated text and spoken commands to the board. Holds no UI: the main screen shows
/// `lastSent` and turns each command into its status text.
@Observable
final class CommandRunner {
    /// The dictated text as last sent, after cleanup and abbreviations.
    private(set) var lastSent = ""
    /// The last thing typed was dictated text, so the next text needs a space before it.
    var needsSpace = false
    /// A text is waiting for the polish model.
    private(set) var polishing = false
    /// The last queued job; each new one waits for it.
    private var tail: Task<Void, Never>?
    /// While a «dile a» runs, the target its text, keys and shortcuts go to in place of the active one.
    private var directedTarget: UInt8?

    private let link: any BoardSender
    private let board: () -> (active: UInt8?, targets: [VozKeyProtocol.Target])
    private let stopDictation: () async -> String
    private let history: HistoryStore
    private let polish: (String) async -> String
    private let answer: (String) async -> String?
    private let plugins: PluginRegistry
    private let speaker: any Speaker

    init(link: any BoardSender,
         board: @escaping () -> (active: UInt8?, targets: [VozKeyProtocol.Target]),
         stopDictation: @escaping () async -> String,
         history: HistoryStore = .shared,
         polish: @escaping (String) async -> String = {
             await PostProcessor.shared.process($0, abbreviations: AbbreviationStore.shared.items)
         },
         answer: @escaping (String) async -> String? = { await PostProcessor.shared.answer($0) },
         plugins: PluginRegistry = .shared, speaker: any Speaker = SystemSpeaker.shared) {
        self.link = link
        self.board = board
        self.stopDictation = stopDictation
        self.history = history
        self.polish = polish
        self.answer = answer
        self.plugins = plugins
        self.speaker = speaker
    }

    convenience init(link: VozKeyLink, dictation: Dictation) {
        self.init(link: link, board: { (link.status?.activeTarget, link.targets) }, stopDictation: { await dictation.stop() })
    }

    /// Chat mode wraps every message in Enter, so messages never run together there.
    var chatMode: Bool {
        let (active, targets) = current()
        guard let active else { return false }
        return targets.first { $0.id == active }?.chat ?? false
    }

    /// The board as the next text sees it: a «dile a» target stands in for the active one.
    private func current() -> (active: UInt8?, targets: [VozKeyProtocol.Target]) {
        let state = board()
        return (directedTarget ?? state.active, state.targets)
    }

    /// Sends `text` and runs `commands` in spoken order. The text goes where the first shortcut puts it,
    /// or else before any other command. With a `target` («dile a»), the text and every command but a
    /// final «cambiar a» go to that target, and the active one is put back before that «cambiar a» runs.
    /// `report` hears each command once it ran, with false for a «cambiar a» that names no target.
    func perform(_ commands: [VoiceCommand], text: String, to target: UInt8? = nil,
                 report: (VoiceCommand, Bool) async -> Void = { _, _ in }) async throws {
        var body = commands
        var switchAfter: VoiceCommand?
        if target != nil, case .switchTo = body.last { switchAfter = body.removeLast() }
        try await directed(to: target) {
            var pending = text
            if !body.contains(where: \.isShortcut), !pending.isEmpty {
                try await sendDictated(pending)
                pending = ""
            }
            for command in body {
                if case .shortcut(let shortcut) = command {
                    let text = pending
                    pending = ""
                    _ = try await logged(command, to: target) { try await press(shortcut, text: text); return nil }
                    await report(command, true)
                } else {
                    if !pending.isEmpty {
                        try await sendDictated(pending)
                        pending = ""
                    }
                    await report(command, try await logged(command, to: target) { try await run(command) })
                }
            }
        }
        if let switchAfter { await report(switchAfter, try await logged(switchAfter, to: nil) { try await run(switchAfter) }) }
    }

    /// Runs `work` and adds `command` to the history after it, so the text it typed comes first.
    /// `work` returns why the command did nothing, if it did nothing. True when it did something.
    private func logged(_ command: VoiceCommand, to target: UInt8?, _ work: () async throws -> String?) async throws -> Bool {
        do {
            let failure = try await work()
            history.record(command, target: target, error: failure)
            return failure == nil
        } catch {
            history.record(command, target: target, error: error.localizedDescription)
            throw error
        }
    }

    /// Runs `work` with `target` chosen on the board, then chooses the previous active target again.
    /// TEXT always follows the active target, so this is how a «dile a» reaches another one.
    private func directed(to target: UInt8?, _ work: () async throws -> Void) async throws {
        guard let target else { return try await work() }
        let previous = board().active
        let moves = previous != target
        if moves { try await link.send(command: VozKeyProtocol.setTarget(target)) }
        directedTarget = target
        defer { directedTarget = nil }
        do {
            try await work()
        } catch {
            if moves, let previous { try? await link.send(command: VozKeyProtocol.setTarget(previous)) }
            throw error
        }
        if moves, let previous { try await link.send(command: VozKeyProtocol.setTarget(previous)) }
    }

    /// Runs a command other than a shortcut (see `press`). Returns why it did nothing: a `switchTo`
    /// that names no target, or a plugin action that failed. A plugin's failure never throws.
    func run(_ command: VoiceCommand) async throws -> String? {
        if command != .send { needsSpace = false } // a key, shortcut or switch breaks the run of text
        switch command {
        case .stop:
            // The text before "parar" was already sent. What the mic caught after it is a breath or
            // noise that a local model turns into "Uh", so it is dropped.
            _ = await stopDictation()
        case .send, .clear, .shortcut:
            break
        case .key(let key):
            try await link.send(key: key)
        case .switchTo(let spoken):
            guard let id = VoiceCommand.resolve(spoken, in: board().targets) else { return String(localized: "Sin destino") }
            try await link.send(command: VozKeyProtocol.setTarget(id))
        case let .plugin(id, action, args):
            switch await plugins.perform(id, action, args: args) {
            case .done: break
            case .inactive: return String(localized: "Plugin desactivado")
            case .failed(let reason): return reason
            }
        }
        return nil
    }

    /// Where the plugins' outputs go. `type` writes the text as is on the active target. `speak`
    /// stops dictation first, as «parar» does, so the mic does not take the voice for dictation.
    /// The last dictation is the newest Historial entry that is not a Comando de voz.
    func pluginOutputs(show: @escaping (String) -> Void) -> PluginOutputs {
        PluginOutputs(type: { [weak self] text in
            guard let self else { return }
            needsSpace = false
            try await link.send(text: text)
        }, speak: { [weak self] text, rate in
            guard let self else { return }
            _ = await stopDictation()
            speaker.speak(text, rate: rate)
        }, show: show, locale: { DictationSettings.shared.language.locale }, lastDictation: { [history] in
            history.items.first { $0.command == nil }?.text
        })
    }

    /// Runs `work` after everything queued before it, so texts and commands said in a row reach
    /// the computer in that order even when polishing one text takes longer than the next.
    func inOrder(_ work: @escaping () async throws -> Void) async throws {
        let previous = tail
        let job = Task {
            await previous?.value
            try await work()
        }
        tail = Task { _ = try? await job.value }
        try await job.value
    }

    /// Dictated text goes out cleaned (if enabled) and with abbreviations expanded. Text that starts
    /// with "procesa" goes out as the model's answer, or as the bare question if there is none.
    /// The raw dictation is saved to the history first, so a failure never loses it.
    func sendDictated(_ text: String) async throws {
        let lexicon = CommandLexicon.current
        if VoiceCommand.question(in: text, lexicon: lexicon) == "" { return } // a leading answer command alone has nothing to process
        let entry = history.record(text)
        do {
            polishing = true
            let expanded: String
            if let question = VoiceCommand.question(in: text, lexicon: lexicon) {
                expanded = await answer(question) ?? question
            } else {
                expanded = await polish(text)
            }
            polishing = false
            lastSent = expanded
            try await link.send(text: (needsSpace && !chatMode ? " " : "") + expanded)
            needsSpace = true
            history.mark(entry, sent: true)
        } catch {
            history.mark(entry, sent: false, error: error.localizedDescription)
            throw error
        }
    }

    /// One target: its variant, following the active selection (so a sleeping target wakes).
    /// Broadcast: each connected slot gets its own variant.
    func press(_ shortcut: Shortcut, text: String) async throws {
        let (status, targets) = current()
        let active = status ?? VozKeyProtocol.broadcastTarget
        if let mando = shortcut.mando { return try await tap(mando, on: active, text: text) }
        let slots = targets.filter(\.connected).map(\.id)
        let plan = Shortcut.segments(shortcut.steps(for: active == VozKeyProtocol.broadcastTarget ? 0xFF : active))
        for (i, segment) in plan.enumerated() {
            switch segment {
            case .text:
                if !text.isEmpty { try await sendDictated(text) }
            case .fixed(let fixed):
                // Typed as written: no post-processing, abbreviations or automatic space.
                if !fixed.isEmpty { try await link.send(text: fixed) }
                needsSpace = false
            case .keys(let keys):
                needsSpace = false
                guard active == VozKeyProtocol.broadcastTarget else {
                    try await link.send(command: VozKeyProtocol.keyCombo(target: VozKeyProtocol.broadcastTarget, keys))
                    continue
                }
                // Broadcast: each slot gets the matching run of its own variant, when it has one.
                for slot in slots {
                    let own = Shortcut.segments(shortcut.steps(for: slot))
                    let mine = own.count == plan.count ? own[i] : segment
                    if case .keys(let k) = mine {
                        try await link.send(command: VozKeyProtocol.keyCombo(target: slot, k))
                    }
                }
            }
        }
    }

    /// An Atajo de mando: the text heard before it, then a tap of its button on one computer.
    private func tap(_ mando: MandoButton, on active: UInt8, text: String) async throws {
        guard VozKeyProtocol.isSingleTarget(active) else { throw MandoError.noComputer }
        if !text.isEmpty { try await sendDictated(text) }
        needsSpace = false
        await MandoRunner.shared.tap(mando, slot: active, link: link)
    }

    /// Auto chat: each slot whose client reports an app gets chat mode on for a chat app
    /// (WoW), off for any other. Slots with no report are left as the user set them.
    func followChat(_ focus: [UInt8: String]) {
        guard FocusProfiles.shared.autoChat else { return }
        for (slot, app) in focus {
            let want = FocusProfiles.shared.wantsChat(app)
            guard let t = board().targets.first(where: { $0.id == slot }), t.chat != want else { continue }
            Task { try? await link.send(command: VozKeyProtocol.setChatMode(slot: slot, want)) }
        }
    }
}
