import Foundation

/// An Agente's long answer in a Llamada → one or two short spoken sentences in its own voice, with the chosen Pulir model.
extension PostProcessor {
    static func summaryPrompt(english: Bool) -> String {
        english ? """
            The user sends you what a programming assistant answered them. Rewrite it shorter, keeping the assistant's own voice:
            first person, talking to the user. Use only facts from that text, never invent any.
            One or two sentences, at most 40 words, to be read aloud. No lists, code, file paths, markdown or «…».
            Reply only with the rewritten text.

            Example of text: «I fixed the login bug: the token expired after 5 minutes because of a wrong constant in auth.ts.
            I changed it to 24 hours and added a test. All 120 tests pass. Should I also update the docs?»
            Example of reply: I fixed the login bug, the token lasted five minutes instead of a day, and the tests pass. Should I update the docs?
            """ : """
            El usuario te envía lo que le respondió un asistente de programación. Reescríbelo más corto conservando la voz del
            asistente: en primera persona, hablándole al usuario. Usa solo datos de ese texto, nunca inventes.
            Una o dos frases, como mucho 40 palabras, para leer en voz alta. Sin listas, código, rutas de archivos, markdown ni «…».
            Responde solo con el texto reescrito.

            Ejemplo de texto: «Arreglé el fallo del login: el token caducaba a los 5 minutos por una constante mal puesta en auth.ts.
            La cambié a 24 horas y añadí un test. Pasan los 120 tests. ¿Actualizo también la documentación?»
            Ejemplo de respuesta: Arreglé el fallo del login, el token duraba cinco minutos en vez de un día, y pasan los tests. ¿Actualizo la documentación?
            """
    }

    /// A summary a small model got wrong: placeholders, or the prompt's example copied back.
    nonisolated static func isUsableSummary(_ summary: String) -> Bool {
        let folded = summary.lowercased()
        return !summary.contains("…") && !summary.contains("...")
            && !folded.contains("cinco minutos en vez de un día") && !folded.contains("five minutes instead of a day")
            && summary.split(whereSeparator: \.isWhitespace).count >= 4
    }

    /// The summary, or nil when the model is unavailable, fails or takes too long.
    func summary(of text: String) async -> String? {
        guard unavailableReason == nil else { return nil }
        let english = DictationSettings.shared.language.promptsInEnglish
        let session = makeSession(instructions: Self.summaryPrompt(english: english) + runnable.instructionSuffix)
        let reply = await Self.respond(to: text, in: session, within: Self.answerTimeout, onGPU: runnable != .apple)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = Self.dropThinking(reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.isUsableSummary(summary) ? summary : nil
    }
}
