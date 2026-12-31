import Foundation

/// "procesa suma dos más dos" → "4": the model answers instead of correcting.
extension PostProcessor {
    /// The default for the current dictation language.
    static var defaultAnswerPrompt: String { DefaultPrompts.answer(english: DictationSettings.shared.language.promptsInEnglish) }

    /// Answers can be longer than corrections, so they get more time.
    static let answerTimeout: Duration = .seconds(10)

    /// A server's model is bigger and further away than the phone's, and it was woken first (`wake`).
    static func answerTimeout(for model: PolishModel) -> Duration { model == .external ? .seconds(30) : answerTimeout }

    /// The chosen model's answer, or nil when it is unavailable, fails or takes too long.
    /// No safety filter: an answer always changes the words.
    func answer(_ question: String) async -> String? {
        guard unavailableReason == nil else { return nil }
        let start = ContinuousClock.now
        let used = runnable
        let language = DictationSettings.shared.language
        let reply = await reply(to: question, instructions: language.instructions(from: answerPrompt), within: Self.answerTimeout(for: used))
        lastRun = (used, ContinuousClock.now - start)
        return reply?.isEmpty == false ? reply : nil
    }

    // MARK: Waking

    /// Only an external model on a computer can be asleep.
    func isAwake(_ chosen: PolishModel) -> Bool { runnable(chosen) != .external || external.isAwake }

    /// Wakes `chosen` if it sleeps, before the time of an answer starts. False when it does not answer;
    /// true when it cannot run, which `unavailableReason` explains.
    func wake(_ chosen: PolishModel) async -> Bool {
        guard runnable(chosen) == .external, unavailableReason(for: chosen) == nil else { return true }
        return await external.wake()
    }
}
