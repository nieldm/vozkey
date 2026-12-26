import Foundation

/// A new Agente made from VozKey: a person's name picked at random, the instructions that tell it
/// who it is and how to answer, and what «contratar agente en vozkey para …» asks for.
enum HcNewAgent {
    /// Short names that dictation hears well and that sound like no command.
    static let names = ["Lucía", "Mateo", "Sofía", "Hugo", "Elena", "Bruno", "Carmen", "Diego", "Julia", "Martín",
                        "Valeria", "Tomás", "Irene", "Nora", "Álvaro", "Marta", "Gonzalo", "Inés", "Rubén", "Clara",
                        "Sergio", "Alba", "Óscar", "Paula", "Andrés", "Laura", "Víctor", "Sara", "Jorge", "Rosa",
                        "Ignacio", "Eva", "Raúl", "Olga", "Fernando", "Nuria", "Emilio", "Celia", "Ramón", "Felipe"]

    static let spanishInstructions = """
        Te llamas {nombre}. Hablas con el usuario a través de VozKey, una app de iPhone que dicta por voz: lo que recibes \
        es una transcripción, con posibles errores de reconocimiento (palabras parecidas, nombres mal escritos). Si algo no \
        cuadra, interpreta la intención o pregunta.
        Tus respuestas se leen en voz alta y, si son largas, se resumen. Por eso:
        - Empieza con la conclusión en una o dos frases.
        - Frases cortas; nada de tablas ni de bloques de código salvo que se pidan.
        - Rutas, comandos y código, menciónalos con palabras y deja el detalle para el final.
        - Mientras trabajas, manda mensajes breves de avance: se oyen en la llamada.
        - Termina con una sola pregunta concreta si necesitas algo.
        Responde en {idioma}.
        """

    static let englishInstructions = """
        Your name is {nombre}. You talk with the user through VozKey, an iPhone app that dictates by voice: what you get \
        is a transcript, with possible recognition errors (similar words, misspelled names). If something does not fit, \
        work out what was meant or ask.
        Your answers are read aloud and, when long, summarized. So:
        - Start with the conclusion in one or two sentences.
        - Short sentences; no tables or code blocks unless asked.
        - Mention paths, commands and code in words and leave the detail for the end.
        - While you work, send short progress messages: they are heard in the call.
        - End with one concrete question if you need something.
        Answer in {idioma}.
        """

    static let phrases = ["contratar agente", "contrata agente", "contratar un agente", "contrata un agente",
                          "contratar a un agente", "contrata a un agente", "contratar otro agente", "contrata otro agente",
                          "contratar nuevo agente", "contratar un nuevo agente", "contrata un nuevo agente",
                          "hire agent", "hire an agent", "hire a new agent", "hire another agent"]
    private static let folderWords: Set = ["en", "in"]
    private static let taskWords: Set = ["para", "que", "y", "con", "to", "and", "that", "for"]

    /// A name no live terminal answers to; nil when all are taken.
    static func pick(avoiding taken: Set<String>, using random: () -> Int = { Int.random(in: 0..<Int.max) }) -> String? {
        let free = names.filter { !taken.contains(HcSpeech.fold($0)) }
        return free.isEmpty ? nil : free[random() % free.count]
    }

    /// The terminal's name for hc: «Álvaro» → «alvaro».
    static func slug(_ name: String) -> String { HcSpeech.fold(name).replacingOccurrences(of: " ", with: "-") }

    /// The instructions with the name and the language in.
    static func instructions(_ text: String, name: String, language: String) -> String {
        text.replacingOccurrences(of: "{nombre}", with: name).replacingOccurrences(of: "{idioma}", with: language)
    }

    /// The language's name in itself: «español», «English».
    static func languageName(_ locale: Locale) -> String {
        let code = locale.language.languageCode?.identifier ?? "es"
        return Locale(identifier: code).localizedString(forLanguageCode: code) ?? code
    }

    /// What «contratar agente [en <carpeta>] [para <tarea>]» asks for. `folder` is one of `folders`,
    /// nil when none was said; `unknownFolder` when the words after «en» name none. nil when it is not that phrase.
    enum Request: Equatable {
        case create(folder: String?, task: String)
        case unknownFolder(String)
    }

    static func request(_ text: String, folders: [String]) -> Request? {
        let folded = HcSpeech.fold(text)
        guard let phrase = phrases.first(where: { folded == $0 || folded.hasPrefix($0 + " ") }) else { return nil }
        var words = folded.dropFirst(phrase.count).split(separator: " ").map(String.init)
        var folder: String?
        if let first = words.first, folderWords.contains(first) {
            words.removeFirst()
            guard let (found, count) = longestFolder(words, folders) else { return .unknownFolder(words.joined(separator: " ")) }
            folder = found
            words.removeFirst(count)
        }
        if let first = words.first, taskWords.contains(first) { words.removeFirst() }
        let task = taskText(text, keeping: words.count)
        return .create(folder: folder, task: task)
    }

    /// The folder whose last part the most leading words spell, spaces and dashes aside: «voz key» → «…/vozkey».
    private static func longestFolder(_ words: [String], _ folders: [String]) -> (String, Int)? {
        for count in stride(from: min(words.count, 5), through: 1, by: -1) {
            let said = words.prefix(count).joined()
            if let folder = folders.first(where: { key(of: $0) == said }) { return (folder, count) }
        }
        return nil
    }

    private static func key(of folder: String) -> String {
        HcSpeech.fold((folder as NSString).lastPathComponent).replacingOccurrences(of: " ", with: "")
    }

    /// The last `count` words of what was said, as said: the task keeps its case and punctuation.
    private static func taskText(_ text: String, keeping count: Int) -> String {
        guard count > 0 else { return "" }
        let words = text.split(whereSeparator: \.isWhitespace)
        let task = words.suffix(count).joined(separator: " ")
        return task.prefix(1).uppercased() + task.dropFirst()
    }
}
