import Foundation
import Observation

/// The commands the app brings, whose spoken phrases the user can edit.
enum BuiltinCommand: String, CaseIterable, Identifiable, Codable, Sendable {
    case send, clear, undo, enter, escape, stop, ask, helper

    var id: Self { self }

    /// What it does at the end of a phrase. "procesa" has none: it goes first (see `VoiceCommand.question`).
    var command: VoiceCommand? {
        switch self {
        case .ask, .helper: nil
        case .send: .send
        case .clear: .clear
        case .undo: .undo
        case .enter: .key(.enter)
        case .escape: .key(.escape)
        case .stop: .stop
        }
    }

    var name: String {
        switch self {
        case .send: String(localized: "Enviar")
        case .clear: String(localized: "Borrar")
        case .undo: String(localized: "Deshacer")
        case .enter: String(localized: "Intro")
        case .escape: String(localized: "Escape")
        case .stop: String(localized: "Parar")
        case .ask: String(localized: "Procesar")
        case .helper: String(localized: "Preguntar a VozKey")
        }
    }

    var detail: String {
        switch self {
        case .send: String(localized: "Envía lo oído y sigue escuchando.")
        case .clear:
            String(localized: "Descarta lo oído y sigue escuchando. Se puede deshacer, y lo borrado queda en el Historial.")
        case .undo: String(localized: "Dicho solo, unos segundos después de borrar: recupera el texto borrado.")
        case .enter: String(localized: "Envía lo oído y pulsa Intro.")
        case .escape: String(localized: "Envía lo oído y pulsa Escape.")
        case .stop: String(localized: "Envía lo oído y deja de escuchar.")
        case .ask: String(localized: "Al principio de la frase: el modelo de Pulir lo procesa y se envía solo su respuesta.")
        case .helper: String(localized: "Al principio del dictado: «VozKey, ¿cómo pongo música?». El Ayudante responde y puede proponer un comando.")
        }
    }

    var symbol: String {
        switch self {
        case .send: "paperplane"
        case .clear: "trash"
        case .undo: "arrow.uturn.backward"
        case .enter: "return"
        case .escape: "escape"
        case .stop: "stop.circle"
        case .ask: "sparkles"
        case .helper: "questionmark.bubble"
        }
    }

    var defaultPhrases: [String] {
        switch self {
        case .send: ["enviar", "envía"]
        case .clear: Ayudante.defaultNames.map { "\($0) borrar" }
        case .undo: ["deshacer", "deshaz"] + Ayudante.defaultNames.map { "\($0) deshacer" }
        case .enter: ["intro", "enter"]
        case .escape: ["escape"]
        case .ask: ["procesa", "procesar"]
        case .helper: Ayudante.defaultNames
        case .stop: ["parar", "terminar", "dejar de escuchar", "deja de escuchar", "parar de escuchar", "para de escuchar"]
        }
    }

    /// The phrases in English, heard when dictating in English or in Automático.
    var defaultEnglishPhrases: [String] {
        switch self {
        case .send: ["send"]
        case .clear: Ayudante.defaultNames.map { "\($0) clear" }
        case .undo: ["undo"] + Ayudante.defaultNames.map { "\($0) undo" }
        case .enter: ["enter", "return"]
        case .escape: ["escape"]
        case .ask: ["process", "answer"]
        case .helper: Ayudante.defaultNames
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

    /// v2 (#60): «borrar» became «VozKey borrar». A list still equal to the old defaults was never
    /// edited and takes the new ones; an edited list stays as the user left it.
    private static let phrasesKey = StorageKey("voiceCommands", version: 2, default: [BuiltinCommand: [String]]())
        .migrating(from: "voiceCommands", as: [BuiltinCommand: [String]].self) { upgrade($0, from: oldClear) }
    private static let englishKey = StorageKey("voiceCommands.en", version: 2, default: [BuiltinCommand: [String]]())
        .migrating(from: "voiceCommands.en", as: [BuiltinCommand: [String]].self) { upgrade($0, from: oldEnglishClear) }
    static let oldClear = ["borrar", "borra", "cancelar", "cancela"]
    static let oldEnglishClear = ["delete", "clear", "cancel"]

    /// Drops a `.clear` list equal to the old defaults, so the new defaults fill it.
    static func upgrade(_ saved: [BuiltinCommand: [String]], from old: [String]) -> [BuiltinCommand: [String]] {
        var saved = saved
        if saved[.clear] == old { saved[.clear] = nil }
        return saved
    }
    private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        phrases = Self.filled(storage[Self.phrasesKey], \.defaultPhrases)
        englishPhrases = Self.filled(storage[Self.englishKey], \.defaultEnglishPhrases)
    }

    func reset() {
        phrases = Self.filled([:], \.defaultPhrases)
        englishPhrases = Self.filled([:], \.defaultEnglishPhrases)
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

    /// Every command: its saved phrases, else its defaults.
    private static func filled(_ saved: [BuiltinCommand: [String]],
                               _ fallback: KeyPath<BuiltinCommand, [String]>) -> [BuiltinCommand: [String]] {
        Dictionary(uniqueKeysWithValues: BuiltinCommand.allCases.map { ($0, saved[$0] ?? $0[keyPath: fallback]) })
    }

    private func save() {
        storage[Self.phrasesKey] = phrases
        storage[Self.englishKey] = englishPhrases
    }
}
