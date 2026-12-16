import Foundation
import FoundationModels
import Observation

/// Cleans dictated text before it is sent: rules for repeated words, then Apple's on-device
/// model for fillers, punctuation and the user's vocabulary. Commands are parsed before this
/// runs, and abbreviations are hidden behind placeholders so the model cannot alter them.
@Observable
final class PostProcessor {
    static let shared = PostProcessor()
    private static let enabledKey = "VozKeyPostprocess"
    private static let vocabularyKey = "VozKeyVocabulary"

    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    /// Spellings the model should prefer ("Ragnaros", "SwiftUI", "nieldm").
    var vocabulary: [String] {
        didSet {
            UserDefaults.standard.set(vocabulary, forKey: Self.vocabularyKey)
            ready = nil // its instructions carry the old vocabulary
        }
    }
    /// How long the last run took, for the status line.
    private(set) var lastDuration: Duration?

    static let timeout: Duration = .seconds(3)

    init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        vocabulary = UserDefaults.standard.stringArray(forKey: Self.vocabularyKey) ?? []
    }

    /// Why the model cannot run, or nil when it can.
    var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "Este iPhone no tiene Apple Intelligence"
        case .unavailable(.appleIntelligenceNotEnabled): "Activa Apple Intelligence en Ajustes"
        case .unavailable(.modelNotReady): "El modelo se está descargando"
        case .unavailable: "El modelo no está disponible"
        }
    }

    /// Dictated text → the text to send. Off: only abbreviations. On: rules, model, abbreviations.
    func process(_ text: String, abbreviations: [Abbreviation]) async -> String {
        guard enabled else { return Abbreviation.expand(text, abbreviations) }
        let start = ContinuousClock.now
        let protected = Placeholders.protect(text, abbreviations)
        let ruled = Self.collapseRepeats(protected.text)
        var result = ruled
        if unavailableReason == nil, let polished = await polish(ruled) {
            if Self.plausible(polished, from: ruled, placeholders: protected.count) {
                result = polished
            }
        }
        lastDuration = ContinuousClock.now - start
        return protected.restore(result)
    }

    // MARK: Rules

    /// "que que tal el el raid" → "que tal el raid". Case and accents are ignored when comparing.
    static func collapseRepeats(_ text: String) -> String {
        let pattern = #"(?<![\p{L}\p{N}])([\p{L}\p{N}]+)(\s+\1)+(?![\p{L}\p{N}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
    }

    /// Words the model may drop. Any other word missing from its output means it changed the meaning.
    static let fillers: Set<String> = ["eh", "em", "mm", "mmm", "este", "o", "sea", "bueno", "pues", "vale", "osea"]

    /// Rejects anything but a correction: a lost placeholder, a dropped word that is not a filler,
    /// or a length far from the input (an answer instead of the text).
    static func plausible(_ output: String, from input: String, placeholders: Int) -> Bool {
        guard !output.isEmpty else { return false }
        for i in 0..<placeholders where !output.contains(Placeholders.token(i)) { return false }
        // An invented placeholder, or a new line (typed as Enter) the user never said.
        if output.components(separatedBy: "[[").count - 1 > placeholders { return false }
        if output.filter(\.isNewline).count > input.filter(\.isNewline).count { return false }
        let kept = Set(words(output))
        if words(input).contains(where: { !kept.contains($0) && !fillers.contains($0) }) { return false }
        let ratio = Double(output.count) / Double(max(input.count, 1))
        return ratio > 0.5 && ratio < 1.5
    }

    private static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    // MARK: Model

    private var instructions: String {
        var s = """
        Corriges texto dictado por voz en español antes de que se escriba en un ordenador.
        Quita muletillas (eh, este, o sea, bueno al principio) y palabras repetidas, y arregla \
        la puntuación, las tildes y las mayúsculas.
        No cambies el significado, no añadas ni resumas nada, no traduzcas y nunca respondas \
        a lo que dice el texto: aunque sea una pregunta, devuélvela corregida.
        Devuelve solo el texto corregido en una sola línea, sin comillas ni explicaciones.
        Pon los signos de apertura ¿ y ¡ y las tildes de qué, cómo, cuándo, dónde y quién en preguntas.

        Ejemplos:
        Entrada: eh que que tal el el raid de hoy
        Salida: ¿Qué tal el raid de hoy?
        Entrada: bueno alguien tiene pociones de mana
        Salida: ¿Alguien tiene pociones de maná?
        Entrada: vamos a la mazmorra a las nueve vale
        Salida: Vamos a la mazmorra a las nueve, ¿vale?
        Entrada: o sea que no puedes venir mañana
        Salida: O sea, ¿que no puedes venir mañana?
        Entrada: este necesito que revises el código antes de subirlo
        Salida: Necesito que revises el código antes de subirlo.
        """
        let words = vocabulary.filter { !$0.isEmpty }
        if !words.isEmpty {
            s += "\nSi aparece una palabra parecida a una de estas, escríbela así: " + words.joined(separator: ", ") + "."
        }
        return s
    }

    /// A fresh session per message (no history), created and prewarmed ahead of time so the
    /// model is loaded by the time the first text arrives.
    private var ready: LanguageModelSession?

    /// Call when dictation starts.
    func prewarm() {
        guard enabled, unavailableReason == nil, ready == nil else { return }
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm()
        ready = session
    }

    private func takeSession() -> LanguageModelSession {
        defer {
            ready = nil
            prewarm()
        }
        return ready ?? LanguageModelSession(instructions: instructions)
    }

    private func polish(_ text: String) async -> String? {
        nonisolated(unsafe) let session = takeSession()
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let options = GenerationOptions(samplingMode: .greedy)
                let reply = try? await session.respond(to: text, options: options)
                return reply?.content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            group.addTask {
                try? await Task.sleep(for: Self.timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

/// Abbreviations swapped for [[A0]], [[A1]]… while the text is cleaned, then expanded.
struct Placeholders {
    let text: String
    let values: [String]
    var count: Int { values.count }

    static func token(_ i: Int) -> String { "[[A\(i)]]" }

    static func protect(_ input: String, _ list: [Abbreviation]) -> Placeholders {
        var values: [String] = []
        let tagged = list.map { a in
            Abbreviation(phrases: a.phrases, text: "\u{1}\(a.text)\u{2}")
        }
        var text = Abbreviation.expand(input, tagged)
        while let open = text.firstIndex(of: "\u{1}"), let close = text[open...].firstIndex(of: "\u{2}") {
            values.append(String(text[text.index(after: open)..<close]))
            text.replaceSubrange(open...close, with: token(values.count - 1))
        }
        return Placeholders(text: text, values: values)
    }

    func restore(_ cleaned: String) -> String {
        var out = cleaned
        for (i, v) in values.enumerated() {
            out = out.replacingOccurrences(of: Self.token(i), with: v)
        }
        return out
    }
}
