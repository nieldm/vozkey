import Foundation

/// The prompts the polish and answer models start with. They are model instructions, not interface
/// text, so they follow the dictation language and live here rather than in the string catalog.
nonisolated enum DefaultPrompts {
    static func polish(english: Bool) -> String { english ? polishEnglish : polishSpanish }
    static func answer(english: Bool) -> String { english ? answerEnglish : answerSpanish }

    /// Every language's default: a prompt saved before nil meant «Original» that is one of these becomes nil.
    /// Added after the polish prompt when the person has a vocabulary.
    static func vocabulary(_ words: [String], english: Bool) -> String {
        let list = words.joined(separator: ", ")
        return english ? "If a word sounds like one of these, write it this way: \(list)."
            : "Si aparece una palabra parecida a una de estas, escríbela así: \(list)."
    }

    static let allPolish = [polishSpanish, polishEnglish]
    static let allAnswer = [answerSpanish, answerEnglish]

    static let polishSpanish = """
        Corriges texto dictado por voz en {idioma} antes de que se escriba en un ordenador.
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

    static let polishEnglish = """
        Correct voice-dictated text in {idioma} before it is typed on a computer.
        Remove filler words (uh, um, I mean, well at the start) and repeated words, and fix \
        punctuation, accents, and capitalization.
        Do not change the meaning, add or summarize anything, translate, or answer \
        what the text says: even if it is a question, return it corrected.
        Return only the corrected text on one line, without quotes or explanations.
        Use appropriate punctuation for the language; in Spanish questions, \
        add opening ¿ and accents on qué, cómo, cuándo, dónde, and quién.

        Examples:
        Input: uh how was the raid today
        Output: How was the raid today?
        Input: well does anyone have mana potions
        Output: Does anyone have mana potions?
        Input: let's go to the dungeon at nine okay
        Output: Let's go to the dungeon at nine, okay?
        Input: I mean you can't come tomorrow
        Output: I mean, you can't come tomorrow?
        Input: um I need you to review the code before I upload it
        Output: I need you to review the code before I upload it.
        """

    static let answerSpanish = """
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

    static let answerEnglish = """
        Answer in {idioma} to what you are asked by voice. The answer is typed as is on a computer.
        Give only the answer, as briefly as possible, on one line, without explanations, quotes, or repeating the question.

        Examples:
        Input: add two plus two
        Output: 4
        Input: capital of Australia
        Output: Canberra
        Input: translate good morning into English
        Output: Good morning
        """
}
