import Foundation

/// One thing the Ayudante may propose: a command that is on now, with how to say it.
struct AyudanteEntry: Hashable, Sendable {
    /// Short and unique within one catalog («enter», «a2», «p5»): the model answers with it.
    let id: String
    /// What it does: «Pon… en Spotify», «Atajo: cerrar app».
    let title: String
    /// How the user says it: «pon <algo> en spotify».
    let phrase: String
    /// What runs once confirmed.
    let command: VoiceCommand
    /// Its argument «text» comes from the model (`PluginVoiceCommand.takesText`).
    var takesText = false

    /// The command with the model's `args`: only «text», and only when it takes text.
    func command(args: [String: String]) -> VoiceCommand? {
        guard takesText else { return command }
        guard case let .plugin(id, action, base) = command,
              let text = args["text"]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return .plugin(id, action, args: base.merging(["text": text]) { $1 })
    }
}

/// What is enabled right now, for the Ayudante's prompt: the built-in commands with the user's
/// phrases, the Atajos, the active plugins' commands and pad actions, the pad's Atajo and plugin
/// buttons, and the huecos. «publicar», «descartar» and «parar» only act on a dictation, so they are
/// told to the model as phrases but never proposed. «procesa» and «VozKey» are left out: whoever asks is
/// already talking to it, and a model that saw them answered every question with «di procesa».
struct AyudanteCatalog: Sendable {
    let entries: [AyudanteEntry]
    /// Phrases of the commands that cannot be proposed: «publicar», «descartar», «parar», «deshacer».
    let phrasesOnly: [(title: String, phrase: String)]

    /// The most lines a prompt carries; a bigger catalog keeps the ones closest to the question.
    static let maxEntries = 40

    static func build(lexicon: CommandLexicon, shortcuts: [Shortcut], plugins: PluginRegistry,
                      padButtons: [PadButton], targets: [VozKeyProtocol.Target]) -> AyudanteCatalog {
        var entries: [AyudanteEntry] = []
        var only: [(String, String)] = []
        for kind in BuiltinCommand.allCases {
            let phrases = lexicon.phrases[kind] ?? []
            guard let first = phrases.first else { continue }
            switch kind {
            case .enter, .escape:
                entries.append(AyudanteEntry(id: kind.rawValue, title: kind.name, phrase: phrases.joined(separator: " / "),
                                             command: kind.command ?? .send))
            case .ask, .helper:
                continue
            case .send, .clear, .undo, .stop:
                only.append((kind.name, first))
            }
        }
        for (i, shortcut) in shortcuts.enumerated() where !shortcut.phrase.isEmpty {
            entries.append(AyudanteEntry(id: "a\(i + 1)", title: String(localized: "Atajo: \(shortcut.summary)"),
                                         phrase: shortcut.phrase, command: .shortcut(shortcut)))
        }
        var seen = Set<VoiceCommand>(entries.map(\.command))
        entries += pluginEntries(lexicon: lexicon, plugins: plugins, seen: &seen)
        entries += padEntries(padButtons, shortcuts: shortcuts, plugins: plugins, seen: &seen)
        let switchWords = lexicon.grammars.first?.switchWords ?? "cambiar a"
        for target in targets where !target.isUSB && !target.name.isEmpty {
            entries.append(AyudanteEntry(id: "h\(target.id + 1)", title: String(localized: "Cambiar el destino a \(target.name)"),
                                         phrase: "\(switchWords) \(target.name)", command: .switchTo(target.name)))
        }
        return AyudanteCatalog(entries: entries, phrasesOnly: only)
    }

    private static func pluginEntries(lexicon: CommandLexicon, plugins: PluginRegistry, seen: inout Set<VoiceCommand>) -> [AyudanteEntry] {
        var entries: [AyudanteEntry] = []
        var n = 0
        for plugin in plugins.activePlugins {
            for command in plugins.voiceCommands(of: plugin.id) {
                let phrase = lexicon.grammars.flatMap { command[grammar: $0] }.first { !$0.isEmpty }
                let voice = VoiceCommand.plugin(plugin.id, command.action, args: command.args)
                guard let phrase, seen.insert(voice).inserted else { continue }
                n += 1
                entries.append(AyudanteEntry(id: "p\(n)", title: "\(plugin.name): \(command.title)",
                                             phrase: command.takesText ? "\(command.leadingVerbs.first ?? "") <texto> \(phrase)"
                                                 .trimmingCharacters(in: .whitespaces) : phrase,
                                             command: voice, takesText: command.takesText))
            }
            for pad in (plugin as? any ProvidesPadActions)?.padActions ?? [] {
                let voice = VoiceCommand.plugin(plugin.id, pad.action, args: pad.args)
                guard seen.insert(voice).inserted else { continue }
                n += 1
                entries.append(AyudanteEntry(id: "p\(n)", title: "\(plugin.name): \(pad.title)",
                                             phrase: String(localized: "botón del Panel"), command: voice))
            }
        }
        return entries
    }

    /// The pad's Atajo and plugin buttons: keys and host actions have no Comando de voz to log and repeat.
    private static func padEntries(_ padButtons: [PadButton], shortcuts: [Shortcut], plugins: PluginRegistry,
                                   seen: inout Set<VoiceCommand>) -> [AyudanteEntry] {
        var entries: [AyudanteEntry] = []
        for (i, button) in padButtons.enumerated() {
            let voice: VoiceCommand
            switch button.action {
            case let .plugin(id, action, args) where plugins.isActive(id): voice = .plugin(id, action, args: args)
            case .shortcut(let id):
                guard let shortcut = shortcuts.first(where: { $0.id == id }) else { continue }
                voice = .shortcut(shortcut)
            default: continue // keys and host actions have no Comando de voz to log and repeat
            }
            guard seen.insert(voice).inserted else { continue }
            entries.append(AyudanteEntry(id: "d\(i + 1)", title: String(localized: "Panel: \(button.title)"),
                                         phrase: String(localized: "botón del Panel"), command: voice))
        }
        return entries
    }

    func entry(_ id: String) -> AyudanteEntry? { entries.first { $0.id == id } }

    /// At most `limit` entries: all of them when they fit, else those sharing the most words with
    /// the question, in catalog order, so the prompt stays small for the on-device model.
    func relevant(to question: String, limit: Int = maxEntries) -> [AyudanteEntry] {
        guard entries.count > limit else { return entries }
        let asked = Set(Self.words(question))
        let scored = entries.enumerated().map { i, e in
            (i, Set(Self.words(e.title + " " + e.phrase)).intersection(asked).count)
        }
        let kept = Set(scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(limit).map(\.0))
        return entries.enumerated().filter { kept.contains($0.offset) }.map(\.element)
    }

    /// The instructions for the model: what to do, then one line per command.
    func instructions(for question: String, english: Bool) -> String {
        let lines = relevant(to: question).map { "- [\($0.id)] «\($0.phrase)»: \($0.title)\($0.takesText ? " (con texto)" : "")" }
        let only = phrasesOnly.map { "- \($0.phrase): \($0.title)" }
        return AyudantePrompt.text(english: english) + "\n\n" + lines.joined(separator: "\n")
            + "\n\n" + AyudantePrompt.phrasesHeader(english: english) + "\n" + only.joined(separator: "\n")
    }

    private static func words(_ s: String) -> [String] {
        VoiceCommand.fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
    }
}

/// The Ayudante's instructions, in the dictation language. Model instructions, not interface text.
nonisolated enum AyudantePrompt {
    static func text(english: Bool) -> String { english ? englishText : spanishText }
    static func phrasesHeader(english: Bool) -> String {
        english ? "Phrases that act on a dictation (never as command):" : "Frases que actúan sobre un dictado (nunca como command):"
    }

    static let spanishText = """
        Eres VozKey, el ayudante de una app que convierte la voz en teclas y acciones en un ordenador.
        Contesta la pregunta en una o dos frases cortas. Si es sobre la app, di qué frase decir. Usa solo los comandos de la lista.
        Si no es sobre la app, contéstala tú, con command null.
        Cada línea de la lista es: [id] «lo que se dice»: qué hace. Si un comando hace lo que se pide, pon su id en "command".
        No copies líneas de la lista. Responde solo con un objeto JSON, sin nada más.
        Para un comando «(con texto)»: si la pregunta dice qué (una canción), args es {"text": "pon <eso>"}; si no, args es {}
        y answer dice la frase. Nunca inventes un id. Si nada sirve, command es null.
        Ejemplos (los id son de ejemplo, usa los de la lista):
        ¿Cómo pulso intro? → {"answer": "Di «intro» al final de la frase.", "command": "enter", "args": {}}
        ¿Cómo pongo música en Spotify? → {"answer": "Di «pon» y la canción, y luego «en Spotify».", "command": "p2", "args": {}}
        Pon Malamente en Spotify → {"answer": "Pongo Malamente en Spotify.", "command": "p2", "args": {"text": "pon Malamente"}}
        ¿Cuánto es dos más dos? → {"answer": "Cuatro.", "command": null, "args": {}}
        """

    static let englishText = """
        You are VozKey, the helper of an app that turns voice into keys and actions on a computer.
        Answer the question in one or two short sentences. If it is about the app, say which phrase to say. Use only the commands in the list.
        If it is not about the app, answer it yourself, with command null.
        Each line of the list is: [id] «what is said»: what it does. If a command does what is asked, put its id in "command".
        Do not copy lines of the list. Reply only with one JSON object, nothing else.
        For a command «(con texto)»: if the question says what (a song), args is {"text": "play <that>"}; otherwise args is {}
        and answer says the phrase. Never invent an id. If nothing fits, command is null.
        Examples (the ids are examples, use those of the list):
        How do I press enter? → {"answer": "Say «enter» at the end of the sentence.", "command": "enter", "args": {}}
        How do I play music on Spotify? → {"answer": "Say «play» and the song, then «on Spotify».", "command": "p2", "args": {}}
        Play Malamente on Spotify → {"answer": "Playing Malamente on Spotify.", "command": "p2", "args": {"text": "play Malamente"}}
        What is two plus two? → {"answer": "Four.", "command": null, "args": {}}
        """
}
