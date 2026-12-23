import Foundation

/// An Agente's long answer in a Llamada → one or two short spoken sentences, with the chosen Pulir model.
extension PostProcessor {
    static func summaryPrompt(english: Bool) -> String {
        english ? """
            Summarize what a programming agent answered in one or two short sentences, to be read aloud.
            Keep what it did, what it found or what it asks. No lists, code, file paths or markdown. Reply only with the summary.
            """ : """
            Resume en una o dos frases cortas lo que respondió un agente de programación, para leerlo en voz alta.
            Conserva qué hizo, qué encontró o qué pregunta. Sin listas, código, rutas de archivos ni markdown. Responde solo con el resumen.
            """
    }

    /// The summary, or nil when the model is unavailable, fails or takes too long.
    func summary(of text: String) async -> String? {
        guard unavailableReason == nil else { return nil }
        let english = DictationSettings.shared.language.promptsInEnglish
        let session = makeSession(instructions: Self.summaryPrompt(english: english) + model.instructionSuffix)
        let reply = await Self.respond(to: text, in: session, within: Self.answerTimeout)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return reply?.isEmpty == false ? Self.dropThinking(reply ?? "") : nil
    }
}
