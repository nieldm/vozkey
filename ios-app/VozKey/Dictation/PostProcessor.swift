import Foundation
import FoundationModels
import MLX
import Observation
import UIKit

/// Cleans dictated text before it is sent: rules for repeated words, then Apple's on-device
/// model for fillers, punctuation and the user's vocabulary. Commands are parsed before this
/// runs, and abbreviations are hidden behind placeholders so the model cannot alter them.
@Observable
final class PostProcessor {
    static let shared = PostProcessor()
    private static let enabledKey = StorageKey("VozKeyPostprocess", default: false)
    private static let vocabularyKey = StorageKey("VozKeyVocabulary", default: [String]())
    private static let modelKey = StorageKey("VozKeyPolishModel", default: PolishModel.apple)
    private static let promptKey = StorageKey<String?>("VozKeyPolishPrompt", default: nil)
    private static let filterKey = StorageKey("VozKeyPolishFilter", default: true)
    private static let answerPromptKey = StorageKey<String?>("VozKeyAnswerPrompt", default: nil)

    var enabled: Bool {
        didSet { storage[Self.enabledKey] = enabled }
    }
    /// Spellings the model should prefer ("Ragnaros", "SwiftUI", "nieldm").
    var vocabulary: [String] {
        didSet {
            storage[Self.vocabularyKey] = vocabulary
            ready = nil // its instructions carry the old vocabulary
        }
    }
    var model: PolishModel {
        didSet {
            storage[Self.modelKey] = model
            ready = nil
        }
    }
    /// The person's own prompt; nil uses the default of the dictation language (`defaultPrompt`),
    /// so a saved «Original» follows the language and any change to the default text.
    private(set) var customPrompt: String? {
        didSet {
            storage[Self.promptKey] = customPrompt
            ready = nil
        }
    }
    /// What the person's own "procesa" prompt says; nil uses `defaultAnswerPrompt`. See `answer`.
    private(set) var customAnswerPrompt: String? {
        didSet { storage[Self.answerPromptKey] = customAnswerPrompt }
    }

    /// What the model is told to do. The vocabulary is added after it. Setting the default text
    /// goes back to the default.
    var prompt: String {
        get { customPrompt ?? Self.defaultPrompt }
        set { customPrompt = newValue == Self.defaultPrompt ? nil : newValue }
    }
    /// What the model is told when you say "procesa" first.
    var answerPrompt: String {
        get { customAnswerPrompt ?? Self.defaultAnswerPrompt }
        set { customAnswerPrompt = newValue == Self.defaultAnswerPrompt ? nil : newValue }
    }
    /// Rejects replies that change the words (see `plausible`). Off for prompts that rewrite.
    var filter: Bool {
        didSet { storage[Self.filterKey] = filter }
    }
    /// Which model polished the last text and how long it took, for the latency label.
    var lastRun: (model: PolishModel, duration: Duration)?

    var isDefaultPrompt: Bool { customPrompt == nil }
    var isDefaultAnswerPrompt: Bool { customAnswerPrompt == nil }

    init(storage: any SettingsStorage = UserDefaultsStorage.app, external: ExternalModel = .shared, codex: CodexAccount = .shared,
         inFront: @escaping () -> Bool = { UIApplication.shared.applicationState == .active }) {
        self.storage = storage
        self.inFront = inFront
        self.external = external
        self.codex = codex
        enabled = storage[Self.enabledKey]
        vocabulary = storage[Self.vocabularyKey]
        model = storage[Self.modelKey]
        filter = storage[Self.filterKey]
        // Before nil meant the default, the default text itself was saved: it becomes nil.
        customPrompt = storage[Self.promptKey].flatMap { DefaultPrompts.allPolish.contains($0) ? nil : $0 }
        customAnswerPrompt = storage[Self.answerPromptKey].flatMap { DefaultPrompts.allAnswer.contains($0) ? nil : $0 }
    }

    private let storage: any SettingsStorage
    private let inFront: () -> Bool
    let external: ExternalModel
    let codex: CodexAccount

    /// The model that can run now. iOS refuses the GPU to an app in the background, and MLX answers
    /// that by ending the app: there, Apple's model, which runs in the system, takes over.
    var runnable: PolishModel { runnable(model) }
    func runnable(_ model: PolishModel) -> PolishModel { !model.needsGPU || inFront() ? model : .apple }

    /// Why the model cannot run, or nil when it can.
    var unavailableReason: String? { unavailableReason(for: model) }

    func unavailableReason(for chosen: PolishModel) -> String? {
        let model = runnable(chosen)
        if model == .external {
            return external.isConfigured ? nil : String(localized: "Configura el modelo externo más abajo")
        }
        if model == .codex {
            return codex.isSignedIn ? nil : String(localized: "Conecta tu cuenta de Codex más abajo")
        }
        guard model == .apple else {
            return Libraries.polish.folder(for: model) == nil ? String(localized: "Descarga \(model.name) más abajo") : nil
        }
        return switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): String(localized: "Este iPhone no tiene Apple Intelligence")
        case .unavailable(.appleIntelligenceNotEnabled): String(localized: "Activa Apple Intelligence en Ajustes")
        case .unavailable(.modelNotReady): String(localized: "El modelo se está descargando")
        case .unavailable: String(localized: "El modelo no está disponible")
        }
    }

    /// Dictated text → the text to send. Off: only abbreviations. On: rules, model, abbreviations.
    func process(_ text: String, abbreviations: [Abbreviation]) async -> String {
        guard enabled else { return Abbreviation.expand(text, abbreviations) }
        let start = ContinuousClock.now
        let used = runnable
        let protected = Placeholders.protect(text, abbreviations)
        let ruled = Self.collapseRepeats(protected.text)
        var result = ruled
        if unavailableReason == nil, let polished = await polish(ruled) {
            if filter ? Self.plausible(polished, from: ruled, placeholders: protected.count) : !polished.isEmpty {
                result = polished
            }
        }
        lastRun = (used, ContinuousClock.now - start)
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

    /// The default for the current dictation language.
    static var defaultPrompt: String { DefaultPrompts.polish(english: DictationSettings.shared.language.promptsInEnglish) }

    private var instructions: String {
        let language = DictationSettings.shared.language
        var s = language.instructions(from: prompt)
        let words = vocabulary.filter { !$0.isEmpty }
        if !words.isEmpty {
            s += "\n" + DefaultPrompts.vocabulary(words, english: language.promptsInEnglish)
        }
        return s + runnable.instructionSuffix
    }

    /// A fresh session per message (no history), created and prewarmed ahead of time so the
    /// model is loaded by the time the first text arrives.
    private var ready: LanguageModelSession?
    /// The instructions `ready` was made with; a change of language or vocabulary makes it stale.
    private var readyInstructions = ""
    private var readyModel = PolishModel.apple

    /// Call when dictation starts.
    func prewarm() {
        if enabled, runnable == .external { Task { await wake(model) } }
        guard enabled, !runnable.isRemote, unavailableReason == nil, ready == nil else { return }
        let session = makeSession()
        try? withError { session.prewarm() }
        ready = session
        readyInstructions = instructions
        readyModel = runnable
    }

    /// Loads the chosen local model in the background, so the first polish does not wait for it.
    func preload() async {
        guard enabled, runnable.needsGPU, let folder = Libraries.polish.folder(for: model) else { return }
        await PolishModels.shared.preload(model, at: folder)
    }

    private func makeSession(instructions text: String? = nil, model: PolishModel? = nil) -> LanguageModelSession {
        let instructions = Instructions(text ?? instructions)
        let model = runnable(model ?? self.model)
        guard model.needsGPU, let folder = Libraries.polish.folder(for: model) else {
            return LanguageModelSession(instructions: instructions)
        }
        let language = PolishModels.shared.language(for: model, at: folder)
        return LanguageModelSession(model: language, instructions: instructions)
    }

    private func takeSession() -> LanguageModelSession {
        defer {
            ready = nil
            prewarm()
        }
        guard let ready, readyModel == runnable, readyInstructions == instructions else { return makeSession() }
        return ready
    }

    private func polish(_ text: String) async -> String? {
        if runnable.isRemote { return await reply(to: text, instructions: instructions, within: runnable.timeout) }
        return await Self.respond(to: text, in: takeSession(), within: runnable.timeout, onGPU: runnable.needsGPU)
    }

    /// One question to the model that can run now, with its own instructions; nil when it is not
    /// available, fails or takes longer than `timeout`. `chosen` stands in for the Pulir model.
    func reply(to text: String, instructions: String, within timeout: Duration = PostProcessor.answerTimeout,
               with chosen: PolishModel? = nil) async -> String? {
        let chosen = chosen ?? model
        guard unavailableReason(for: chosen) == nil else { return nil }
        let runnable = runnable(chosen)
        if runnable.isRemote { return await askRemote(runnable, text, instructions: instructions, within: timeout) }
        let session = makeSession(instructions: instructions + runnable.instructionSuffix, model: chosen)
        return await Self.respond(to: text, in: session, within: timeout, onGPU: runnable.needsGPU)
    }

    /// The same with Herramientas, for Apple's model and an external one. Each call goes through `call`,
    /// which limits them; the caller sets the time by cancelling.
    func reply(to text: String, instructions: String, with chosen: PolishModel, tools: [AppTool],
               call: @escaping @MainActor @Sendable (String, [String: String]) async -> String) async throws -> String {
        if chosen == .external { return try await external.converse(text, instructions: instructions, tools: tools, call: call) }
        let modelTools = try tools.map { tool in
            let name = tool.name
            return try ModelTool(name: name, description: tool.description, parameters: tool.parameters) { await call(name, $0) }
        }
        let session = LanguageModelSession(tools: modelTools, instructions: Instructions(instructions))
        return Self.dropThinking(try await session.respond(to: text).content)
    }

    /// The request's own timeout counts from the last byte, so a server that trickles is cut off here.
    private func askRemote(_ model: PolishModel, _ text: String, instructions: String, within timeout: Duration) async -> String? {
        let external = external, codex = codex
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                model == .codex ? try? await codex.reply(to: text, instructions: instructions, within: timeout)
                    : try? await external.reply(to: text, instructions: instructions, within: timeout)
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// The model's reply to `text`, or nil when it fails or takes longer than `timeout`.
    /// With `onGPU` it also gives up when the app leaves the front, before iOS takes the GPU away.
    private static func respond(to text: String, in session: LanguageModelSession, within timeout: Duration, onGPU: Bool) async -> String? {
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let options = GenerationOptions(samplingMode: .greedy)
                let reply = try? await withError { try await session.respond(to: text, options: options) }
                return reply.map { Self.dropThinking($0.content) }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            if onGPU {
                group.addTask {
                    for await _ in NotificationCenter.default.notifications(named: UIApplication.willResignActiveNotification).map({ _ in () }) { break }
                    return nil
                }
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

extension PostProcessor {
    /// Without any `<think>…</think>` block a reasoning model may still write first.
    nonisolated static func dropThinking(_ reply: String) -> String {
        var text = reply
        if let end = text.range(of: "</think>") { text = String(text[end.upperBound...]) }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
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
