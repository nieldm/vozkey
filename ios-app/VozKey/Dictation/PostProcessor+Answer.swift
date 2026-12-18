import Foundation

/// "procesa suma dos más dos" → "4": the model answers instead of correcting.
extension PostProcessor {
    static let defaultAnswerPrompt = """
        Respondes en {idioma} a lo que te piden por voz. La respuesta se escribe tal cual en un ordenador.
        Da solo la respuesta, lo más breve posible, en una sola línea, sin explicaciones, sin comillas \
        y sin repetir la pregunta.

        Ejemplos:
        Entrada: suma dos más dos
        Salida: 4
        Entrada: capital de Australia
        Salida: Canberra
        Entrada: traduce buenos días al inglés
        Salida: Good morning
        """

    /// Answers can be longer than corrections, so they get more time.
    static let answerTimeout: Duration = .seconds(10)

    /// The chosen model's answer, or nil when it is unavailable, fails or takes too long.
    /// No safety filter: an answer always changes the words.
    func answer(_ question: String) async -> String? {
        guard unavailableReason == nil else { return nil }
        let start = ContinuousClock.now
        let session = makeSession(instructions: DictationSettings.shared.language.instructions(from: answerPrompt) + model.instructionSuffix)
        let reply = await Self.respond(to: question, in: session, within: Self.answerTimeout)
        lastRun = (model, ContinuousClock.now - start)
        return reply?.isEmpty == false ? reply : nil
    }
}
