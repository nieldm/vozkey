import Foundation
import Observation

/// What answers the Ayudante: the Pulir model in the app, a fake in tests.
protocol AyudanteModel: AnyObject {
    /// Why it cannot answer now, or nil when it can.
    var unavailableReason: String? { get }
    /// The model's raw reply, or nil when it fails or takes too long.
    func reply(to question: String, instructions: String) async -> String?
    /// It can call Herramientas; otherwise it only answers and proposes one command.
    var usesTools: Bool { get }
    /// Answers after calling the `tools` it needs through `call`.
    func reply(to question: String, instructions: String, tools: [AppTool],
               call: @escaping @MainActor @Sendable (String, [String: String]) async -> String) async throws -> String
    /// False while a model on a server may be asleep.
    var isAwake: Bool { get }
    /// Wakes it; false when it does not answer.
    func wake() async -> Bool
}

extension AyudanteModel {
    var usesTools: Bool { false }
    var isAwake: Bool { true }
    func wake() async -> Bool { true }
    func reply(to question: String, instructions: String, tools: [AppTool],
               call: @escaping @MainActor @Sendable (String, [String: String]) async -> String) async throws -> String { "" }
}

/// The model chosen for the Ayudante, run by `PostProcessor`, with the time of a «procesa» answer.
final class PolishAyudanteModel: AyudanteModel {
    private var model: PolishModel { AyudanteSettings.shared.model ?? PostProcessor.shared.model }
    var unavailableReason: String? { PostProcessor.shared.unavailableReason(for: model) }
    /// The models on this app's GPU are too small to be trusted with a keyboard until tried;
    /// Codex is asked without Herramientas.
    var usesTools: Bool { AyudanteSettings.shared.usesTools && model.takesTools }

    func reply(to question: String, instructions: String) async -> String? {
        await PostProcessor.shared.reply(to: question, instructions: instructions,
                                         within: PostProcessor.answerTimeout(for: model), with: model)
    }

    var isAwake: Bool { PostProcessor.shared.isAwake(model) }
    func wake() async -> Bool { await PostProcessor.shared.wake(model) }

    func reply(to question: String, instructions: String, tools: [AppTool],
               call: @escaping @MainActor @Sendable (String, [String: String]) async -> String) async throws -> String {
        try await PostProcessor.shared.reply(to: question, instructions: instructions, with: model, tools: tools, call: call)
    }
}

/// What the user chose for the Ayudante.
@Observable
final class AyudanteSettings {
    static let shared = AyudanteSettings()
    private static let modelKey = StorageKey<PolishModel?>("VozKeyAyudanteModel", default: nil)
    private static let toolsKey = StorageKey("VozKeyAyudanteTools", default: true)
    private static let opensCallKey = StorageKey("VozKeyAyudanteOpensCall", default: true)

    /// nil: the same as Pulir.
    var model: PolishModel? { didSet { storage[Self.modelKey] = model } }
    var usesTools: Bool { didSet { storage[Self.toolsKey] = usesTools } }
    /// «VozKey, …» opens a Llamada with it; off, it answers on a card and the dictation goes on.
    var opensCall: Bool { didSet { storage[Self.opensCallKey] = opensCall } }
    @ObservationIgnored private let storage: any SettingsStorage

    init(storage: any SettingsStorage = UserDefaultsStorage.app) {
        self.storage = storage
        model = storage[Self.modelKey]
        usesTools = storage[Self.toolsKey]
        opensCall = storage[Self.opensCallKey]
    }
}

/// What the Ayudante said, and the command it proposes, if any, waiting for Ejecutar or Cancelar.
struct AyudanteProposal: Equatable {
    let answer: String
    /// A command of the catalog, with the model's arguments; nil when it only answers.
    let command: VoiceCommand?
    /// How the card names it: the entry's title.
    let title: String?
}

/// «VozKey, ¿cómo pongo música en Spotify?»: a question about the app, answered by the Pulir model
/// from what is enabled now. It may propose one command of the catalog, which runs only once confirmed.
@Observable
final class Ayudante {
    static let shared = Ayudante()

    /// The card on the main screen.
    private(set) var pending: AyudanteProposal?
    private(set) var thinking = false

    @ObservationIgnored var model: any AyudanteModel

    // The request in course, see Ayudante+Tools.
    /// What it has done for the last request; the card shows it.
    var steps: [AyudanteStep] = []
    /// A step that waits for «sí» or «no».
    var asking: String?
    var running: Bool { run != nil }
    var run: AyudanteRun?
    @ObservationIgnored var answerAsked: ((Bool) -> Void)?
    @ObservationIgnored var endRun: (() -> Void)?
    @ObservationIgnored var memory = AyudanteMemory()

    init(model: any AyudanteModel = PolishAyudanteModel()) {
        self.model = model
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VozKeyAyudanteDemo") { self.model = DemoAyudanteModel() }
        #endif
    }

    /// Asks the model and shows its answer. A command outside `catalog` is dropped: only the answer stays.
    @discardableResult
    func ask(_ question: String, catalog: AyudanteCatalog, english: Bool) async -> AyudanteProposal {
        let proposal: AyudanteProposal
        if question.isEmpty {
            proposal = AyudanteProposal(answer: String(localized: "Dime qué quieres hacer después de «VozKey»."), command: nil, title: nil)
        } else if let reason = model.unavailableReason {
            proposal = AyudanteProposal(answer: String(localized: "El ayudante usa el modelo de Pulir y no está listo: \(reason)."),
                                        command: nil, title: nil)
        } else {
            thinking = true
            let raw = await model.reply(to: memory.held ? memory.question(question) : question, instructions: catalog.instructions(for: question, english: english))
            thinking = false
            proposal = raw.map { Self.proposal(from: $0, catalog: catalog) }
                ?? AyudanteProposal(answer: String(localized: "El modelo no respondió a tiempo."), command: nil, title: nil)
        }
        if memory.held { memory.add(question, proposal.answer, steps: []) }
        pending = proposal
        return proposal
    }

    /// Before a question: a model on a server may have unloaded itself, and loading it again would eat the
    /// question's time. `onWait` is told when it has to wake. A card that says so when it does not answer.
    func wake(onWait: () -> Void = {}) async -> AyudanteProposal? {
        guard !model.isAwake, model.unavailableReason == nil else { return nil }
        onWait()
        thinking = true
        let awake = await model.wake()
        thinking = false
        guard !awake else { return nil }
        let proposal = AyudanteProposal(answer: String(localized: "El modelo no contesta. ¿Está encendido su servidor?"),
                                        command: nil, title: nil)
        pending = proposal
        return proposal
    }

    /// Ejecutar: hands the proposed command to `run` and closes the card. Nothing runs without one.
    func confirm(_ run: (VoiceCommand) async throws -> Void) async throws {
        guard let command = pending?.command else { return cancel() }
        pending = nil
        try await run(command)
    }

    func cancel() {
        pending = nil
        steps = []
    }

    func show(_ proposal: AyudanteProposal?) { pending = proposal }

    // MARK: Parsing

    /// The model's reply as a proposal. Not JSON: the whole reply is the answer. An id that is not in
    /// `catalog`, or a text command without its text, proposes nothing.
    static func proposal(from raw: String, catalog: AyudanteCatalog) -> AyudanteProposal {
        let reply = PostProcessor.dropThinking(raw)
        guard let json = jsonObject(in: reply) else { return echoed(reply, catalog: catalog) }
        let answer = (json["answer"] as? String).map { sanitized($0, catalog: catalog) } ?? ""
        let args = (json["args"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        let chosen = (json["command"] as? String).flatMap { catalog.entry($0.trimmingCharacters(in: .whitespaces)) }
        let entry = agreeing(chosen, with: answer, catalog: catalog)
        let command = entry?.command(args: args)
        let fallback = entry.map(say) ?? String(localized: "No tengo respuesta.")
        return AyudanteProposal(answer: answer.isEmpty ? fallback : answer, command: command, title: command == nil ? nil : entry?.title)
    }

    /// A small model often says the right phrase but picks the id of another line: «Di «qué hacen los
    /// agentes»» with the id of «cambiar a Portátil». When the answer quotes phrases, the command must be
    /// one of them: the chosen entry if it matches, else the entry the answer names, else none.
    static func agreeing(_ chosen: AyudanteEntry?, with answer: String, catalog: AyudanteCatalog) -> AyudanteEntry? {
        let quotes = quoted(in: answer)
        guard !quotes.isEmpty else { return chosen }
        if let chosen, quotes.contains(where: { says(chosen, $0) }) { return chosen }
        return catalog.entries.first { entry in quotes.contains { says(entry, $0) } }
    }

    /// What `text` says between «», folded.
    private static func quoted(in text: String) -> [String] {
        text.matches(of: /«([^«»]+)»/).map { VoiceCommand.fold($0.output.1) }.filter { !$0.isEmpty }
    }

    /// `quote` is one of the entry's phrases: the same words, or with a «<texto>», its fixed words
    /// before or after it («pon Malamente en spotify» for «ponme <texto> en spotify»).
    private static func says(_ entry: AyudanteEntry, _ quote: String) -> Bool {
        entry.phrase.split(separator: "/").contains { variant in
            let parts = variant.split(separator: /<[^>]*>/, omittingEmptySubsequences: false)
            let fixed = parts.map { VoiceCommand.fold($0).split(separator: " ").joined(separator: " ") }
            guard parts.count > 1 else { return quote == fixed[0] }
            let head = fixed.first ?? "", tail = fixed.last ?? ""
            return (!head.isEmpty && (quote + " ").hasPrefix(head + " ")) || (!tail.isEmpty && (" " + quote).hasSuffix(" " + tail))
        }
    }

    /// No JSON: a small model often echoes a catalog line («p7 | ponme <texto> en spotify | texto») or just
    /// an id. That id is the command; a text command without its text only says its phrase.
    private static func echoed(_ reply: String, catalog: AyudanteCatalog) -> AyudanteProposal {
        let first = reply.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if let m = first.range(of: #"^\s*\[?[A-Za-z]+\d*\]?(?=\s*([|:\]]|$))"#, options: .regularExpression),
           let entry = catalog.entry(first[m].trimmingCharacters(in: CharacterSet(charactersIn: "[] "))) {
            let command = entry.takesText ? nil : entry.command
            return AyudanteProposal(answer: say(entry), command: command, title: command == nil ? nil : entry.title)
        }
        let answer = sanitized(reply, catalog: catalog)
        return AyudanteProposal(answer: answer.isEmpty ? String(localized: "No tengo respuesta.") : answer, command: nil, title: nil)
    }

    /// «Di «pon … en spotify».»: how to say an entry, with no placeholder.
    static func say(_ entry: AyudanteEntry) -> String {
        String(localized: "Di «\(spoken(entry.phrase))».")
    }

    private static func spoken(_ phrase: String) -> String {
        phrase.replacingOccurrences(of: #"<[^>]*>"#, with: "…", options: .regularExpression)
            .split(separator: "/").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? phrase
    }

    /// The answer as the user sees it: no ids, no catalog «|» lines, no «<texto>» placeholders.
    static func sanitized(_ text: String, catalog: AyudanteCatalog) -> String {
        var out = text.split(whereSeparator: \.isNewline).map { line -> String in
            let fields = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count > 1 else { return String(line) }
            return String(localized: "Di «\(spoken(fields.count > 1 && catalog.entry(fields[0]) != nil ? fields[1] : fields[0]))».")
        }.joined(separator: " ")
        for id in catalog.entries.map(\.id) where id.contains(where: \.isNumber) {
            out = out.replacingOccurrences(of: #"\[?(?<![A-Za-z0-9])\#(id)(?![A-Za-z0-9])\]?:?"#, with: "", options: .regularExpression)
        }
        out = out.replacingOccurrences(of: #"<[^>]*>"#, with: "…", options: .regularExpression)
        return out.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The first `{` to the last `}`, as a JSON object: models often wrap it in prose or ```json fences.
    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
              let data = String(text[open...close]).data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: Trigger

    /// «VozKey» as speech recognition writes it; the default phrases of «Preguntar a VozKey»,
    /// which the user edits in Ajustes › Comandos de voz.
    static let defaultNames = ["vozkey", "voz key", "vos key", "boskey", "voskey", "bozkey", "boz key", "voz qui", "vozqui",
                               "boski", "voski", "bosky", "vosky", "bosqui", "vosqui", "voice key",
                               // Apple's recognizer, in Spanish and in English.
                               "bosque", "vaky"]

    /// The question after a leading «VozKey» (one of the `.helper` phrases), trimmed; empty when nothing
    /// follows the name; nil when the text does not start with it. Only at the start: «le dije a VozKey…» is dictation.
    static func question(in text: String, lexicon: CommandLexicon = .current) -> String? {
        guard let span = nameSpan(in: text, lexicon: lexicon) else { return nil }
        // The name's own comma or period goes; a «¿» opens the question.
        let rest = text.dropFirst(span.upperBound).drop { $0.isWhitespace || ($0.isPunctuation && !"¿¡".contains($0)) }
        return String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where the leading «VozKey», as heard («Bosky,»), sits in `text`, as character offsets without
    /// its punctuation, for highlighting and for writing the name right.
    static func nameSpan(in text: String, lexicon: CommandLexicon = .current) -> Range<Int>? {
        let spoken = text.split(whereSeparator: \.isWhitespace)
        for phrase in lexicon.phrases[.helper] ?? [] {
            let words = VoiceCommand.fold(phrase).split(separator: " ")
            guard !words.isEmpty, words.count <= spoken.count,
                  spoken.prefix(words.count).map({ VoiceCommand.fold($0) }) == words.map(String.init) else { continue }
            let first = spoken[0], last = spoken[words.count - 1]
            var end = last.endIndex
            while end > last.startIndex, text[text.index(before: end)].isPunctuation { end = text.index(before: end) }
            return text.distance(from: text.startIndex, to: first.startIndex)..<text.distance(from: text.startIndex, to: end)
        }
        return nil
    }

    /// `text` with a leading «Bosky» or «voz key» written «VozKey»; unchanged when it does not start with the name.
    static func named(_ text: String, lexicon: CommandLexicon = .current) -> String {
        guard let span = nameSpan(in: text, lexicon: lexicon) else { return text }
        return String(text.prefix(span.lowerBound)) + "VozKey" + String(text.dropFirst(span.upperBound))
    }

    /// What is asked of the Ayudante, without a leading «procesa»: said to VozKey, it means the same question.
    static func request(_ text: String, lexicon: CommandLexicon = .current) -> String {
        VoiceCommand.question(in: text, lexicon: lexicon) ?? text
    }

    static func isTriggered(_ text: String, lexicon: CommandLexicon = .current) -> Bool { question(in: text, lexicon: lexicon) != nil }

    /// «sí» / «yes» confirms and «no» cancels while the card is up; nil for anything else.
    static func confirmation(_ text: String) -> Bool? {
        let said = VoiceCommand.fold(text)
        if ["si", "sí", "yes", "vale", "ok", "okay", "ejecutar", "ejecuta", "si ejecutalo", "si por favor", "yes please"].contains(said) {
            return true
        }
        if ["no", "cancelar", "cancela", "cancel", "no gracias", "no thanks"].contains(said) { return false }
        return nil
    }
}

#if DEBUG
/// For the Maestro flow: always proposes «intro».
final class DemoAyudanteModel: AyudanteModel {
    /// The main screen asks once per launch.
    nonisolated(unsafe) static var asked = false
    var unavailableReason: String? { nil }
    func reply(to question: String, instructions: String) async -> String? {
        #"{"answer": "Di «intro» al final de la frase.", "command": "enter", "args": {}}"#
    }
}
#endif
