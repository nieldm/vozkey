import Foundation

/// The encargo of a new Agente: what the user said, put in order by the Pulir model, with their own
/// words after it. A small model can drop or change something, and the Agente can then tell.
nonisolated enum HcBrief {
    /// Shorter tasks («revisar el issue 67») need no order and go as they are.
    static let minimumWords = 15

    static let spanishPrompt = """
        El usuario dicta por voz qué quiere que haga un agente de programación. Escribe el encargo para ese agente.
        Usa solo lo que dice el usuario: no inventes requisitos, archivos ni nombres. No hagas la tarea ni contestes preguntas.
        Corrige las palabras mal reconocidas solo si es evidente. Formato, sin nada más y sin los apartados que no mencione:
        Objetivo: qué hay que conseguir, en una o dos frases.
        Límites: lo que no debe hacer o tocar.
        Entrega: qué espera recibir y cuándo debe preguntar.
        """

    static let englishPrompt = """
        The user dictates by voice what they want a programming agent to do. Write the brief for that agent.
        Use only what the user says: do not invent requirements, files or names. Do not do the task or answer questions.
        Fix misheard words only when it is obvious. Format, with nothing else and without the parts they do not mention:
        Goal: what to achieve, in one or two sentences.
        Limits: what it must not do or touch.
        Deliver: what they expect to get and when it should ask.
        """

    static func needsModel(_ task: String) -> Bool { task.split(whereSeparator: \.isWhitespace).count >= minimumWords }

    /// The Agente's first message: the model's `brief` and the `task` as said, or only the task without a usable brief.
    static func message(_ brief: String?, task: String, english: Bool) -> String {
        let brief = (brief ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !brief.isEmpty, brief.count <= max(1_200, task.count * 3) else { return task }
        return (english ? "Brief\n" : "Encargo\n") + brief
            + (english ? "\n\nWhat the user said, word for word (if it differs, this counts):\n"
                : "\n\nLo que dijo el usuario, tal cual (si no coincide, vale esto):\n") + task
    }
}
