import Foundation

/// Everything that makes spoken commands depend on the language: the phrases of the built-in
/// commands and the grammar of «cambiar a» / «switch to» and of target names («hueco dos»,
/// «slot two», «la Deck», «the Deck»). One value, passed whole, so no caller can get the phrases
/// of one language and the grammar of another.
struct CommandLexicon: Equatable, Sendable {
    /// The grammar of one spoken language.
    enum Grammar: CaseIterable, Sendable {
        case spanish, english

        /// «cambiar a <destino>», as a regex over the end of the text.
        var switchPattern: String {
            switch self {
            case .spanish: #"(^|\s)cambia(r)?\s+a(l)?\s+\S.*$"#
            case .english: #"(^|\s)switch\s+to\s+\S.*$"#
            }
        }

        var articles: [String] {
            switch self {
            case .spanish: ["el", "la", "los", "las"]
            case .english: ["the"]
            }
        }

        /// The words of «cambiar a <destino>», as written in the Historial.
        var switchWords: String {
            switch self {
            case .spanish: "cambiar a"
            case .english: "switch to"
            }
        }

        /// The word before a slot number: «hueco dos».
        var slotWord: String {
            switch self {
            case .spanish: "hueco"
            case .english: "slot"
            }
        }

        /// Words for every target at once.
        var allWords: [String] {
            switch self {
            case .spanish: ["todos", "todas"]
            case .english: ["all", "everyone"]
            }
        }

        /// Slot numbers as words, from one.
        var numbers: [String] {
            switch self {
            case .spanish: ["uno", "dos", "tres", "cuatro"]
            case .english: ["one", "two", "three", "four"]
            }
        }
    }

    var phrases: [BuiltinCommand: [String]]
    var grammars: [Grammar]
    /// The phrases of the active plugins in these grammars. They come last: a built-in command,
    /// a shortcut or «cambiar a» that says the same words wins.
    var plugins: [PluginPhrase] = []

    /// One phrase that runs a plugin action.
    struct PluginPhrase: Hashable, Sendable {
        var phrase: String
        var command: VoiceCommand
        /// The text before the phrase goes to the action as «text» (`PluginVoiceCommand.takesText`).
        var takesText = false
        /// `PluginVoiceCommand.leadingVerbs`.
        var leadingVerbs: [String] = []
        /// `PluginVoiceCommand.maxTextLength`.
        var maxTextLength: Int?

        /// Whether `text`, the words before the phrase, may be this command's argument.
        func accepts(_ text: String) -> Bool {
            guard takesText else { return true }
            if let maxTextLength, text.count > maxTextLength { return false }
            guard !leadingVerbs.isEmpty else { return true }
            let spoken = VoiceCommand.fold(text).split(separator: " ")
            return leadingVerbs.contains { verb in
                let words = VoiceCommand.fold(verb).split(separator: " ")
                return spoken.count > words.count && Array(spoken.prefix(words.count)) == words
            }
        }
    }

    /// The grammars a dictation language speaks: Automático hears Spanish and English; the
    /// languages with no command words of their own use the Spanish ones.
    static func grammars(for language: SpeechLanguage) -> [Grammar] {
        switch language {
        case .english: [.english]
        case .auto: [.spanish, .english]
        default: [.spanish]
        }
    }

    /// The lexicon for `language`, with the phrases saved in `store` and those of the active plugins.
    static func `for`(_ language: SpeechLanguage, store: VoiceCommandStore = .shared, plugins: PluginRegistry = .shared) -> CommandLexicon {
        let grammars = grammars(for: language)
        let spoken = plugins.activePlugins.flatMap { plugin in
            plugins.voiceCommands(of: plugin.id).flatMap { command in
                grammars.flatMap { command[grammar: $0] }
                    .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    .map { PluginPhrase(phrase: $0, command: .plugin(plugin.id, command.action, args: command.args), takesText: command.takesText,
                                          leadingVerbs: command.leadingVerbs, maxTextLength: command.maxTextLength) }
            }
        }
        return CommandLexicon(phrases: store.phrases(for: language), grammars: grammars, plugins: spoken)
    }

    /// The plugin phrases that never run, each with the command that is heard in its place: a
    /// built-in command, a shortcut, «cambiar a», or another plugin with the same words.
    func pluginConflicts(shortcuts: [Shortcut]) -> [(phrase: PluginPhrase, winner: VoiceCommand)] {
        var lexicon = self
        lexicon.plugins = []
        return plugins.enumerated().compactMap { i, entry in
            if let m = VoiceCommand.match(entry.phrase, shortcuts: shortcuts, lexicon: lexicon) { return (entry, m.command) }
            let same = plugins.prefix(i).first { VoiceCommand.fold($0.phrase) == VoiceCommand.fold(entry.phrase) && $0.command != entry.command }
            return same.map { (entry, $0.command) }
        }
    }

    /// The lexicon of the dictation language chosen in Ajustes.
    static var current: CommandLexicon { .for(DictationSettings.shared.language) }
}

extension PluginVoiceCommand {
    /// The phrases said in `grammar`.
    subscript(grammar grammar: CommandLexicon.Grammar) -> [String] {
        get { grammar == .english ? english : spanish }
        set { if grammar == .english { english = newValue } else { spanish = newValue } }
    }
}
