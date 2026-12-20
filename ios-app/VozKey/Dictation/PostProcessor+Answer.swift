import Foundation

/// "procesa suma dos más dos" → "4": the model answers instead of correcting.
extension PostProcessor {
    private static let defaultAnswerPromptKey = "Prompt predeterminado de respuesta"
    static var defaultAnswerPromptSource: String { String(localized: defaultAnswerPromptKey, locale: Locale(identifier: "es")) }
    static var defaultAnswerPrompt: String { String(localized: defaultAnswerPromptKey) }
    static func defaultAnswerPrompt(locale: Locale) -> String { String(localized: defaultAnswerPromptKey, locale: locale) }

    func isDefaultAnswerPrompt(_ value: String) -> Bool {
        value == Self.defaultAnswerPromptSource || value == Self.defaultAnswerPrompt
            || value == Self.defaultAnswerPrompt(locale: Locale(identifier: "en"))
    }

    /// Answers can be longer than corrections, so they get more time.
    static let answerTimeout: Duration = .seconds(10)

    /// The chosen model's answer, or nil when it is unavailable, fails or takes too long.
    /// No safety filter: an answer always changes the words.
    func answer(_ question: String) async -> String? {
        guard unavailableReason == nil else { return nil }
        let start = ContinuousClock.now
        let language = DictationSettings.shared.language
        let selected = isDefaultAnswerPrompt ? Self.defaultAnswerPrompt(locale: language.promptLocale) : answerPrompt
        let session = makeSession(instructions: language.instructions(from: selected) + model.instructionSuffix)
        let reply = await Self.respond(to: question, in: session, within: Self.answerTimeout)
        lastRun = (model, ContinuousClock.now - start)
        return reply?.isEmpty == false ? reply : nil
    }
}
