import Foundation

/// What the hc plugin hears and says: which Terminal de hc a spoken name means, what a «dile a»
/// asks for, the last answer on a screen, and the spoken notice of a status change.
enum HcSpeech {
    /// What «dile a <terminal> …» asks for.
    enum Request: Equatable {
        case send(terminal: String, text: String)
        case interrupt(terminal: String)
        case read(terminal: String)
        /// Said back instead: no text, or a name that fits several terminals.
        case refuse(String)
    }

    /// Longest name tried, in words: «lets vr vibe unity tab 2».
    private static let maxNameWords = 7
    private static let stopWords: Set = ["para", "parar", "detente", "stop", "alto"]
    private static let readWords: Set = ["lee", "leeme", "lee la respuesta", "leeme la respuesta", "read", "read it"]
    private static let numbers = ["cero": "0", "uno": "1", "una": "1", "dos": "2", "tres": "3", "cuatro": "4", "cinco": "5",
                                  "seis": "6", "siete": "7", "ocho": "8", "nueve": "9", "diez": "10", "one": "1", "two": "2",
                                  "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]

    /// Lowercase, no accents or punctuation, numbers as digits, single spaces: «Vozkey / Tab dos» → «vozkey tab 2».
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .replacingOccurrences(of: #"[\p{P}\p{S}]"#, with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).map { numbers[String($0)] ?? String($0) }.joined(separator: " ")
    }

    /// The names a terminal answers to: its name, its place and the project in it, its title, its address.
    static func names(of terminal: HcTerminal) -> Set<String> {
        var names = [terminal.voiceName, terminal.tabName, terminal.name, terminal.place, terminal.title, terminal.address,
                     terminal.place?.components(separatedBy: " / ").first,
                     terminal.address.split(separator: "/").last.map(String.init)].compactMap { $0 }.map(fold)
        // «t7» is often heard as «t 7».
        names += names.filter { $0.range(of: #"^t\d+$"#, options: .regularExpression) != nil }.map { "t " + $0.dropFirst() }
        return Set(names.filter { !$0.isEmpty })
    }

    /// The terminals that `spoken` names: by voice name first, then by any name; Agentes first when a name fits several.
    static func matches(_ spoken: String, in terminals: [HcTerminal]) -> [HcTerminal] {
        let key = fold(spoken)
        let live = terminals.filter { $0.state == "live" }
        let byVoice = live.filter { $0.voiceName.map(fold) == key }
        let found = byVoice.isEmpty ? live.filter { names(of: $0).contains(key) } : byVoice
        let agents = found.filter(\.isAgent)
        return agents.isEmpty ? found : agents
    }

    /// What follows «dile a»: the longest run of words that names a terminal, then the message.
    /// nil when no run of words names one, so the words may name something else.
    static func request(_ words: String, terminals: [HcTerminal], english: Bool) -> Request? {
        let spoken = words.split(whereSeparator: \.isWhitespace)
        guard !spoken.isEmpty else { return nil }
        for count in (1...min(maxNameWords, spoken.count)).reversed() {
            let name = spoken.prefix(count).joined(separator: " ")
            let found = matches(name, in: terminals)
            guard !found.isEmpty else { continue }
            let said = name.trimmingCharacters(in: .punctuationCharacters)
            guard found.count == 1 else {
                let list = found.map(\.spokenName).joined(separator: ", ")
                return .refuse(english ? "Several terminals are called \(said): \(list)" : "Hay varias terminales «\(said)»: \(list)")
            }
            let address = found[0].address
            let message = spoken.dropFirst(count).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet(charactersIn: ",;:.").union(.whitespaces))
            let folded = fold(message)
            if folded.isEmpty { return .refuse(english ? "What should I tell \(said)?" : "¿Qué le digo a «\(said)»?") }
            if stopWords.contains(folded) { return .interrupt(terminal: address) }
            if readWords.contains(folded) { return .read(terminal: address) }
            return .send(terminal: address, text: message)
        }
        return nil
    }

    /// `text` as it is read aloud: no links, file paths, code or markdown marks; what the screen shows keeps them.
    static func speakable(_ text: String) -> String {
        var out = text
        let drops = [
            #"```[\s\S]*?```"#,                                     // code blocks
            #"`[^`\n]*`"#,                                           // inline code
            #"\b(?:https?|ftp|ssh|file)://\S+"#,                    // links
            #"\bwww\.\S+"#,
            #"(?:~|\.{1,2})?/(?:[\w.@+-]+/)*[\w.@+-]+"#,           // paths: /a/b, ~/a, ./a
            #"\b[\w-]+(?:/[\w.-]+)+\.\w{1,6}\b"#,               // a/b/c.swift
            #"\b[\w-]+\.(?:swift|ts|tsx|js|py|md|json|yaml|yml|rs|go|kt|java|sh|txt|plist)\b(?::\d+)?"#, // file.swift:12
        ]
        for pattern in drops {
            out = out.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        out = out.replacingOccurrences(of: #"[*_#>|]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\(\s*\)|\[\s*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([,.;:])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// «lee la respuesta», said alone: in a Llamada it reads the Agente's last answer at once.
    static func isReadRequest(_ text: String) -> Bool { readWords.contains(fold(text)) }

    /// The last thing an Agente said on its screen. For Claude Code, the last «⏺» block that is
    /// not a tool call, without the prompt box below; otherwise the last paragraph.
    static func lastAnswer(_ screen: String, limit: Int = 700) -> String {
        if let last = answers(screen, limit: limit).last { return last }
        let lines = withoutPromptBox(screen)
        let text = lines.reversed().drop { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        return joined(Array(text.prefix { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.reversed()), limit: limit)
    }

    /// Every Claude Code «⏺» block on the screen that is not a tool call, in order: what the
    /// Agente said while it worked as well as its last answer.
    static func answers(_ screen: String, limit: Int = 700) -> [String] {
        blocks(screen, limit: limit).map(\.text)
    }

    /// The answers that something follows on the screen (a tool call, another answer, the working
    /// line), so the Agente is done writing them; the last one may still be growing.
    static func finishedAnswers(_ screen: String, limit: Int = 700) -> [String] {
        blocks(screen, limit: limit).filter(\.followed).map(\.text)
    }

    private static func blocks(_ screen: String, limit: Int) -> [(text: String, followed: Bool)] {
        let lines = withoutPromptBox(screen)
        // A running tool's «⏺» blinks: «  Bash(…)» and its «  ⎿» output end a block as well.
        // A collapsed tool line, «Searching for 1 pattern… (ctrl+o to expand)», ends one too.
        let blockEnds: (String) -> Bool = { line in
            ["✻", "※", "⏺", "⎿", "❯", "───"].contains { line.hasPrefix($0) }
                || line.range(of: #"^\s{1,2}([A-Z][A-Za-z]+\(|⎿)"#, options: .regularExpression) != nil
                || line.range(of: #"\(ctrl\+[a-z] to [a-z]+\)\s*$"#, options: .regularExpression) != nil
        }
        return lines.indices.compactMap { start in
            let line = lines[start]
            guard line.hasPrefix("⏺ "), line.dropFirst(2).range(of: #"^[A-Za-z]+\("#, options: .regularExpression) == nil else { return nil }
            var block = [String(line.dropFirst(2))]
            var followed = false
            for next in lines[(start + 1)...] {
                if blockEnds(next) { followed = true; break }
                block.append(next)
            }
            let answer = joined(block, limit: limit)
            return answer.isEmpty || isNotice(answer) ? nil : (answer, followed)
        }
    }

    /// A Claude Code line about a background task, not something the Agente said:
    /// «Background command "…" completed (exit code 0)».
    private static func isNotice(_ block: String) -> Bool {
        block.range(of: #"^(Background command|Command was moved to the background|Agent "|Task ")"#, options: .regularExpression) != nil
            || block.range(of: #"\((exit code \d+|completed|killed|failed)\)\s*$"#, options: .regularExpression) != nil
    }

    /// The screen without the prompt box and status lines at the bottom, which start at the first rule above them.
    private static func withoutPromptBox(_ screen: String) -> [String] {
        let lines = screen.components(separatedBy: "\n")
        guard let rule = lines.lastIndex(where: { $0.hasPrefix("───") }),
              let top = lines[..<rule].lastIndex(where: { $0.hasPrefix("───") }) else { return lines }
        return Array(lines[..<top])
    }

    private static func joined(_ block: [String], limit: Int) -> String {
        let answer = block.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.count > limit ? String(answer.prefix(limit)) + "…" : answer
    }

    /// The terminals a plain «dile a» would not reach, by address, with the hueco that takes their name.
    static func clashes(_ terminals: [HcTerminal], huecos: [String]) -> [String: String] {
        var found: [String: String] = [:]
        for terminal in terminals where terminal.state == "live" {
            let names = names(of: terminal)
            if let hueco = huecos.first(where: { names.contains(fold($0)) }) { found[terminal.address] = hueco }
        }
        return found
    }

    /// The spoken notice of a new status: done, blocked or error, nil for the others.
    static func notice(_ status: HcStatus, of terminal: String, english: Bool) -> String? {
        let message = status.msg.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        switch status.state {
        case "done": return english ? "\(terminal) is done" : "\(terminal) terminó"
        case "blocked":
            let head = english ? "\(terminal) is waiting for you" : "\(terminal) espera tu respuesta"
            return message.map { "\(head): \($0)" } ?? head
        case "error":
            let head = english ? "\(terminal) failed" : "\(terminal) dio un error"
            return message.map { "\(head): \($0)" } ?? head
        default: return nil
        }
    }

    /// The Agentes by machine, the core's own first: «En occulus: vozkey / tab 2, terminado.».
    static func agentList(_ terminals: [HcTerminal], core: String, english: Bool) -> String {
        let agents = terminals.filter(\.isAgent)
        guard !agents.isEmpty else { return english ? "No agents are running" : "No hay ningún Agente" }
        let machines = Dictionary(grouping: agents) { $0.machine ?? core }
        let order = [core] + machines.keys.filter { $0 != core }.sorted()
        return order.compactMap { machine in
            machines[machine].map { list in
                let items = list.map { "\($0.spokenName), \(stateWord($0.status?.state ?? "", english: english))" }
                return (english ? "On \(machine): " : "En \(machine): ") + items.joined(separator: "; ") + "."
            }
        }.joined(separator: " ")
    }

    /// The status in the language of the screen, which can differ from the dictation's.
    static func shownState(_ state: String) -> String {
        stateWord(state, english: Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true)
    }

    static func stateWord(_ state: String, english: Bool) -> String {
        switch state {
        case "working": english ? "working" : "trabajando"
        case "done": english ? "done" : "terminado"
        case "blocked": english ? "waiting for you" : "esperando respuesta"
        case "error": english ? "failed" : "con error"
        case "idle": english ? "idle" : "inactivo"
        default: state
        }
    }
}
