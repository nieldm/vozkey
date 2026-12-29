import Foundation

/// A new Agente made from VozKey: a person's name picked at random, the instructions that tell it
/// who it is and how to answer, and what «contratar agente en vozkey para …» asks for.
enum HcNewAgent {
    /// Short names that dictation hears well and that sound like no command, each with its voice: the gender by
    /// hand, the two voices of each gender in turn, so Sofía gets Sofia, Elena Elena and Mateo Mateo with Kitten.
    static let voices: [(name: String, voice: PluginVoice)] = [
        ("Lucía", .female(1)), ("Mateo", .male(1)), ("Sofía", .female(0)), ("Hugo", .male(0)), ("Elena", .female(1)),
        ("Bruno", .male(1)), ("Carmen", .female(0)), ("Diego", .male(0)), ("Julia", .female(1)), ("Martín", .male(1)),
        ("Valeria", .female(0)), ("Tomás", .male(0)), ("Irene", .female(1)), ("Nora", .female(0)), ("Álvaro", .male(1)),
        ("Marta", .female(1)), ("Gonzalo", .male(0)), ("Inés", .female(0)), ("Rubén", .male(1)), ("Clara", .female(1)),
        ("Sergio", .male(0)), ("Alba", .female(0)), ("Óscar", .male(1)), ("Paula", .female(1)), ("Andrés", .male(0)),
        ("Laura", .female(0)), ("Víctor", .male(1)), ("Sara", .female(1)), ("Jorge", .male(0)), ("Rosa", .female(0)),
        ("Ignacio", .male(1)), ("Eva", .female(1)), ("Raúl", .male(0)), ("Olga", .female(0)), ("Fernando", .male(1)),
        ("Nuria", .female(1)), ("Emilio", .male(0)), ("Celia", .female(0)), ("Ramón", .male(1)), ("Felipe", .male(0)),
    ]
    static let names = voices.map(\.name)

    /// The voice of one of `names`, accents and case aside; nil for any other name, which gets the voice of «Respuesta hablada».
    static func voice(of name: String) -> PluginVoice? {
        let key = HcSpeech.fold(name)
        return voices.first { HcSpeech.fold($0.name) == key }?.voice
    }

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

    /// A new Agente's first message: a greeting, so the Llamada hears it soon, then the task if there is one.
    /// Not in the instructions, so it holds with the user's own too.
    static func greeting(then task: String, english: Bool) -> String {
        let greet = english ? "Greet in one sentence: say your name and that you're ready." : "Saluda en una frase: di tu nombre y que estás listo."
        guard !task.isEmpty else { return greet }
        return greet + (english ? " Then: " : " Después: ") + task
    }

    /// The language's name in itself: «español», «English».
    static func languageName(_ locale: Locale) -> String {
        let code = locale.language.languageCode?.identifier ?? "es"
        return Locale(identifier: code).localizedString(forLanguageCode: code) ?? code
    }

    /// A machine where Agentes can start, with its folders: `name` nil for the core.
    struct Machine: Equatable {
        var name: String?
        var folders: [String]
    }

    /// What «contratar agente [en <carpeta o máquina>] [para <tarea>]» asks for. `folder` is one of the
    /// machine's, nil when none was said; `machine` nil is the core. `unknownFolder` when the words after
    /// «en» name neither. nil when it is not that phrase.
    enum Request: Equatable {
        case create(machine: String?, folder: String?, task: String)
        case unknownFolder(String)
    }

    /// `machines` the core first: a folder there wins over one of the same name elsewhere, and a
    /// folder over a machine of the same name.
    static func request(_ text: String, machines: [Machine]) -> Request? {
        let folded = HcSpeech.fold(text)
        guard let phrase = phrases.first(where: { folded == $0 || folded.hasPrefix($0 + " ") }) else { return nil }
        var words = folded.dropFirst(phrase.count).split(separator: " ").map(String.init)
        var place: (machine: String?, folder: String?) = (nil, nil)
        if let first = words.first, folderWords.contains(first) {
            words.removeFirst()
            guard let (found, count) = longestPlace(words, machines) else { return .unknownFolder(words.joined(separator: " ")) }
            place = found
            words.removeFirst(count)
        }
        if let first = words.first, taskWords.contains(first) { words.removeFirst() }
        let task = taskText(text, keeping: words.count)
        return .create(machine: place.machine, folder: place.folder, task: task)
    }

    /// The folder whose last part, or else the machine whose name, the most leading words spell, spaces
    /// and dashes aside: «voz key» → «…/vozkey», «pie pi» → piepi. With the number of words it took.
    private static func longestPlace(_ words: [String], _ machines: [Machine]) -> ((machine: String?, folder: String?), Int)? {
        for count in stride(from: min(words.count, 5), through: 1, by: -1) {
            let said = words.prefix(count).joined()
            for machine in machines {
                if let folder = machine.folders.first(where: { key(of: ($0 as NSString).lastPathComponent) == said }) {
                    return ((machine.name, folder), count)
                }
            }
            if let name = machines.compactMap(\.name).first(where: { key(of: $0) == said }) { return ((name, nil), count) }
        }
        return nil
    }

    private static func key(of name: String) -> String {
        HcSpeech.fold(name).replacingOccurrences(of: " ", with: "")
    }

    /// The last `count` words of what was said, as said: the task keeps its case and punctuation.
    private static func taskText(_ text: String, keeping count: Int) -> String {
        guard count > 0 else { return "" }
        let words = text.split(whereSeparator: \.isWhitespace)
        let task = words.suffix(count).joined(separator: " ")
        return task.prefix(1).uppercased() + task.dropFirst()
    }
}
