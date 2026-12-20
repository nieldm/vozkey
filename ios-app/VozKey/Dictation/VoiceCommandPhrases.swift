import Foundation
import Observation

/// The commands the app brings, whose spoken phrases the user can edit.
enum BuiltinCommand: String, CaseIterable, Identifiable, Codable, Sendable {
    case send, clear, enter, escape, stop, ask

    var id: Self { self }

    /// What it does at the end of a phrase. "procesa" has none: it goes first (see `VoiceCommand.question`).
    var command: VoiceCommand? {
        switch self {
        case .ask: nil
        case .send: .send
        case .clear: .clear
        case .enter: .key(.enter)
        case .escape: .key(.escape)
        case .stop: .stop
        }
    }

    var name: String {
        switch self {
        case .send: String(localized: "Enviar")
        case .clear: String(localized: "Borrar")
        case .enter: String(localized: "Intro")
        case .escape: String(localized: "Escape")
        case .stop: String(localized: "Parar")
        case .ask: String(localized: "Procesar")
        }
    }

    var detail: String {
        switch self {
        case .send: String(localized: "Envía lo oído y sigue escuchando.")
        case .clear: String(localized: "Descarta lo oído y sigue escuchando.")
        case .enter: String(localized: "Envía lo oído y pulsa Intro.")
        case .escape: String(localized: "Envía lo oído y pulsa Escape.")
        case .stop: String(localized: "Envía lo oído y deja de escuchar.")
        case .ask: String(localized: "Al principio de la frase: el modelo de Pulir lo procesa y se envía solo su respuesta.")
        }
    }

    var symbol: String {
        switch self {
        case .send: "paperplane"
        case .clear: "trash"
        case .enter: "return"
        case .escape: "escape"
        case .stop: "stop.circle"
        case .ask: "sparkles"
        }
    }

    var defaultPhrases: [String] {
        switch self {
        case .send: ["enviar", "envía"]
        case .clear: ["borrar", "borra", "cancelar", "cancela"]
        case .enter: ["intro", "enter"]
        case .escape: ["escape"]
        case .ask: ["procesa", "procesar"]
        case .stop: ["parar", "terminar", "dejar de escuchar", "deja de escuchar", "parar de escuchar", "para de escuchar"]
        }
    }

    /// The phrases in English, heard when dictating in English or in Automático.
    var defaultEnglishPhrases: [String] {
        switch self {
        case .send: ["send"]
        case .clear: ["delete", "clear", "cancel"]
        case .enter: ["enter", "return"]
        case .escape: ["escape"]
        case .ask: ["process", "answer"]
        case .stop: ["stop", "finish", "stop listening"]
        }
    }
}

/// The phrases that trigger each built-in command, in two editable lists: `phrases` (Spanish, also
/// used for the languages without command words of their own) and `englishPhrases`. A command
/// missing from the saved data keeps its defaults, so a command added in a later version works
/// without the user doing anything. An empty list turns the command off in that language.
@Observable
final class VoiceCommandStore {
    static let shared = VoiceCommandStore()

    var phrases: [BuiltinCommand: [String]] { didSet { save() } }
    var englishPhrases: [BuiltinCommand: [String]] { didSet { save() } }

    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "voiceCommands") {
        self.defaults = defaults
        self.key = key
        phrases = Self.load(defaults, key, \.defaultPhrases)
        englishPhrases = Self.load(defaults, key + ".en", \.defaultEnglishPhrases)
    }

    func reset() {
        phrases = Self.filled(\.defaultPhrases)
        englishPhrases = Self.filled(\.defaultEnglishPhrases)
    }

    /// The list a grammar edits.
    subscript(grammar grammar: CommandLexicon.Grammar) -> [BuiltinCommand: [String]] {
        get { grammar == .english ? englishPhrases : phrases }
        set { if grammar == .english { englishPhrases = newValue } else { phrases = newValue } }
    }

    /// The phrases heard when dictating in `language`: those of each of its grammars.
    func phrases(for language: SpeechLanguage) -> [BuiltinCommand: [String]] {
        let grammars = CommandLexicon.grammars(for: language)
        return Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { command in
            (command, grammars.flatMap { self[grammar: $0][command] ?? [] })
        })
    }

    private static func filled(_ phrases: KeyPath<BuiltinCommand, [String]>) -> [BuiltinCommand: [String]] {
        Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { ($0, $0[keyPath: phrases]) })
    }

    private static func load(_ defaults: UserDefaults, _ key: String,
                             _ fallback: KeyPath<BuiltinCommand, [String]>) -> [BuiltinCommand: [String]] {
        let saved = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([BuiltinCommand: [String]].self, from: $0) } ?? [:]
        return Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { ($0, saved[$0] ?? $0[keyPath: fallback]) })
    }

    private func save() {
        if let data = try? JSONEncoder().encode(phrases) { defaults.set(data, forKey: key) }
        if let data = try? JSONEncoder().encode(englishPhrases) { defaults.set(data, forKey: key + ".en") }
    }
}
