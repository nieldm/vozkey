import Foundation

/// An Agente's long answer in a Llamada → one or two short spoken sentences in its own voice, with the chosen Pulir model.
extension PostProcessor {
    static func summaryPrompt(english: Bool) -> String {
        english ? """
            You get the answer of a programming agent. Say it again yourself, as that agent talking to the user, in the first person
            («I changed…», «I found…», «Do you want me to…?»), in one or two short sentences to be read aloud.
            Never talk about «the agent». Keep what it did, what it found or what it asks. No lists, code, file paths or markdown.
            Reply only with those sentences.
            """ : """
            Recibes la respuesta de un agente de programación. Dila tú, como ese agente hablando al usuario, en primera persona
            («He cambiado…», «Encontré…», «¿Quieres que…?»), en una o dos frases cortas para leer en voz alta.
            Nunca hables de «el agente». Conserva qué hizo, qué encontró o qué pregunta. Sin listas, código, rutas de archivos ni markdown.
            Responde solo con esas frases.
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
