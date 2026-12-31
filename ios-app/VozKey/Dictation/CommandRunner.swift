import Observation
import UIKit

/// Sends dictated text and spoken commands to the board. Holds no UI: the main screen shows
/// `lastSent` and turns each command into its status text. Without a board, dictated text goes to
/// the clipboard and the commands that act on an Ordenador do nothing and say why.
@Observable
final class CommandRunner {
    /// The dictated text as last sent, after cleanup and abbreviations.
    private(set) var lastSent = ""
    /// The last thing typed was dictated text, so the next text needs a space before it.
    var needsSpace = false
    /// Texts copied for lack of a board, so the screen can say «Copiado» for the one that just was.
    private(set) var copies = 0
    /// A text is waiting for the polish model.
    private(set) var polishing = false
    /// The last queued job; each new one waits for it.
    private var tail: Task<Void, Never>?
    /// While a «dile a» runs, the target its text, keys and shortcuts go to in place of the active one.
    private var directedTarget: UInt8?
    /// The Atajos running now, outermost first, so one that launches itself stops instead of looping.
    var runningShortcuts: [Shortcut.ID] = []

    let link: any BoardSender
    private let board: () -> (active: UInt8?, targets: [VozKeyProtocol.Target])
    private let stopDictation: () async -> String
    /// What is being heard and not yet sent, nil when the mic is off: a Llamada's answer waits for it.
    private let heard: () -> String?
    private let history: HistoryStore
    private let polish: (String) async -> String
    private let answer: (String) async -> String?
    private let plugins: PluginRegistry
    private let speaker: any Speaker
    /// Where dictated text goes when there is no board.
    private let copy: (String) -> Void

    init(link: any BoardSender,
         board: @escaping () -> (active: UInt8?, targets: [VozKeyProtocol.Target]),
         stopDictation: @escaping () async -> String,
         heard: @escaping () -> String? = { nil },
         history: HistoryStore = .shared,
         polish: @escaping (String) async -> String = {
             await PostProcessor.shared.process($0, abbreviations: AbbreviationStore.shared.items)
         },
         answer: @escaping (String) async -> String? = { await PostProcessor.shared.answer($0) },
         plugins: PluginRegistry = .shared, speaker: any Speaker = VoiceRouter.shared,
         copy: @escaping (String) -> Void = { UIPasteboard.general.string = $0 }) {
        self.link = link
        self.board = board
        self.stopDictation = stopDictation
        self.heard = heard
        self.history = history
        self.polish = polish
        self.answer = answer
        self.plugins = plugins
        self.speaker = speaker
        self.copy = copy
    }

    convenience init(link: any BoardLink, dictation: Dictation) {
        self.init(link: link, board: { (link.status?.activeTarget, link.targets) }, stopDictation: { await dictation.stop() },
                  // Talking before the first phrase is transcribed counts as heard, so an answer does not cut it.
                  heard: { dictation.phase == .listening ? dictation.transcript + (dictation.speaking ? " …" : "") : nil })
    }

    /// Chat mode wraps every message in Enter, so messages never run together there.
    var chatMode: Bool {
        let (active, targets) = current()
        guard let active else { return false }
        return targets.first { $0.id == active }?.chat ?? false
    }

    /// The board as the next text sees it: a «dile a» target stands in for the active one.
    func current() -> (active: UInt8?, targets: [VozKeyProtocol.Target]) {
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
                    guard link.hasBoard else {
                        if !text.isEmpty { try await sendDictated(text) }
                        await report(command, try await logged(command, to: target) { Self.boardMissing(command) })
                        continue
                    }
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
        // Without a board there is no target to choose: the text is copied all the same.
        guard let target, link.hasBoard else { return try await work() }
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
        if command.needsBoard, !link.hasBoard { return Self.boardMissing(command) }
        switch command {
        case .stop:
            // The text before "parar" was already sent. What the mic caught after it is a breath or
            // noise that a local model turns into "Uh", so it is dropped.
            _ = await stopDictation()
        case .send, .clear, .undo, .shortcut:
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
    /// The last dictation is the newest Historial entry that is not a Comando de voz. `reply` speaks the
    /// same way, waits for the end and then calls `listen`, which starts dictation.
    func pluginOutputs(show: @escaping (String) -> Void, listen: @escaping () async -> Void = {}) -> PluginOutputs {
        PluginOutputs(type: { [weak self] text in
            guard let self else { return }
            needsSpace = false
            try await link.send(text: text)
        }, speak: { [weak self] text, rate, voice in
            guard let self else { return }
            _ = await stopDictation()
            speaker.speak(text, rate: rate, voice: voice)
        }, show: show, notify: { title, body, agent in
            NoticePoster.shared.postUnlessOnScreen(Notice(title: title, body: body, agent: agent))
        }, locale: { DictationSettings.shared.language.locale }, lastDictation: { [history] in
            history.items.first { $0.command == nil && $0.ayudante != true }?.text
        }, huecoNames: { [weak self] in
            self?.board().targets.map(\.name).filter { !$0.isEmpty } ?? []
        }, reply: { [weak self] text, voice in
            guard let self else { return }
            await replyInCall(text, voice: voice, listen: listen)
        }, voiceName: { [speaker] in speaker.name(of: $0) }, listen: listen, summarize: { await PostProcessor.shared.summary(of: $0) },
           prepare: { await PostProcessor.shared.reply(to: $0, instructions: $1) })
    }

    /// A Llamada's answer never cuts the user off: it waits while something is being heard (up to
    /// `patience`), and what the mic still held when it stopped goes to the Llamada instead of being lost.
    func replyInCall(_ text: String, voice: PluginVoice? = nil, listen: () async -> Void, patience: Duration = .seconds(60)) async {
        _ = try? await waitUntil(deadline: .now + patience) { heard()?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false }
        // With the mic off, stopping gives back the last dictation, already sent: only a live mic's text is new.
        let listening = heard() != nil
        let left = await stopDictation().trimmingCharacters(in: .whitespacesAndNewlines)
        if listening, !left.isEmpty, let call = plugins.activeCall {
            _ = history.record(left)
            await call.say(left)
        }
        await speaker.speakToEnd(text, rate: 1, voice: voice)
        await listen()
    }

    /// Runs `work` in order with `target` chosen, for what follows the active target (text), and then puts the active one back.
    func act(on target: UInt8, _ work: @escaping () async throws -> Void) async throws {
        try await inOrder {
            self.needsSpace = false
            try await self.directed(to: target, work)
        }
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
            guard link.hasBoard else {
                copy(expanded)
                copies += 1
                needsSpace = false
                history.mark(entry, .copied)
                return
            }
            try await link.send(text: (needsSpace && !chatMode ? " " : "") + expanded)
            needsSpace = true
            history.mark(entry, sent: true)
        } catch {
            history.mark(entry, sent: false, error: error.localizedDescription)
            throw error
        }
    }

    /// Why a command that acts on an Ordenador did nothing without a board.
    static func boardMissing(_ command: VoiceCommand) -> String {
        String(localized: "«\(command.phrase())» necesita la placa VozKey")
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
