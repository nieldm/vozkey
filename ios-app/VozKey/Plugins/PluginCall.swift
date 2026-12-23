import Foundation

/// One line of a Llamada: what the user said or what the other side answered.
struct CallLine: Identifiable, Equatable, Sendable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

/// A Llamada as the screen shows it: who is on the other side, what it is doing, and the conversation.
struct PluginCall: Equatable, Sendable {
    /// Who is called: «vozkey / tab 2».
    var title: String
    /// What it is doing now, in words: «trabajando».
    var status: String
    var lines: [CallLine] = []
    /// It is working on the last thing said; its answer is read when it comes.
    var waiting = false

    /// The phrases that end a Llamada, said alone.
    static let hangUpPhrases: Set = ["colgar", "cuelga", "cuelgo", "terminar llamada", "termina la llamada", "fin de la llamada",
                                     "hang up", "end call", "end the call"]

    static func isHangUp(_ text: String) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .replacingOccurrences(of: #"[\p{P}]"#, with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return hangUpPhrases.contains(folded)
    }
}

/// A plugin that holds Llamadas: while `call` is on, every dictation goes to `say` and the answers
/// are read through `PluginContext.reply`, which listens again once they are said.
protocol HoldsCalls: VozKeyPlugin {
    var call: PluginCall? { get }
    /// A dictation said during the Llamada.
    func say(_ text: String) async
    func hangUp()
}
