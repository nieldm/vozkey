import Foundation

/// One line of a Llamada: what the user said or what the other side answered.
struct CallLine: Identifiable, Equatable, Sendable {
    var id = UUID()
    let fromUser: Bool
    /// What is read aloud: the answer, or its summary.
    let text: String
    /// The whole answer when `text` is its summary: the screen shows it, «más detalle» reads it.
    var detail: String?
    /// Set on the separator where a Llamada started, in a conversation kept across them: «Llamada · 28 dic 10:15».
    var callStarted: Date?
    /// The photos and files sent with it.
    var attachments: [ChatAttachment] = []
}

/// A photo or file sent to an Agente with a message: where it landed beside its terminal, and a thumbnail when it
/// is an image.
struct ChatAttachment: Codable, Hashable, Sendable {
    var name: String
    /// As the Agente's machine sees it.
    var path: String
    var thumbnail: Data?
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
    /// Long answers are read as a summary; off, they are read whole. Kept for the next Llamada.
    var summarizes = PluginCall.summarizesSaved

    private static let summarizesKey = StorageKey("call.summarizes", default: true)
    static var summarizesSaved: Bool {
        get { UserDefaultsStorage.app[summarizesKey] }
        set { UserDefaultsStorage.app[summarizesKey] = newValue }
    }

    /// The phrases that end a Llamada, said alone.
    static let hangUpPhrases: Set = ["colgar", "cuelga", "cuelgo", "terminar llamada", "termina la llamada", "fin de la llamada",
                                     "hang up", "end call", "end the call"]

    /// The phrases that ask for the whole last answer, said alone.
    static let moreDetailPhrases: Set = ["mas detalle", "mas detalles", "dame mas detalle", "dame mas detalles", "con mas detalle",
                                         "mas detalle por favor", "more detail", "more details", "tell me more"]

    static func isHangUp(_ text: String) -> Bool { hangUpPhrases.contains(fold(text)) }
    static func isMoreDetail(_ text: String) -> Bool { moreDetailPhrases.contains(fold(text)) }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
            .replacingOccurrences(of: #"[\p{P}]"#, with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// What opens a Llamada, at the start of a dictation: «llamar a Pedro».
    /// «llamara Pedro» is «llamar a Pedro» as speech recognition may write it.
    static let callPhrases = ["llama al agente", "llamar al agente", "llama a la agente", "llama a", "llamar a", "llamara", "llamale a",
                              "call the agent", "call agent", "call"]

    /// The name after a leading «llama a», or nil when the text does not start with one.
    static func callee(in text: String) -> String? {
        let folded = fold(text)
        for phrase in callPhrases where folded.hasPrefix(phrase + " ") {
            return String(folded.dropFirst(phrase.count + 1))
        }
        return nil
    }

    /// The last answer that was summarized, whole.
    var lastDetail: String? { lines.last { !$0.fromUser && $0.callStarted == nil }?.detail }
}

/// The other side of a Llamada: while `call` is on, every dictation goes to `say`.
protocol TakesCalls: AnyObject {
    var call: PluginCall? { get }
    /// A dictation said during the Llamada.
    func say(_ text: String) async
    func hangUp()
}

/// A plugin that holds Llamadas. Its answers are read through `PluginContext.reply`, which listens
/// again once they are said.
protocol HoldsCalls: VozKeyPlugin, TakesCalls {
    /// Opens a Llamada with what `name` names, all of it; false when it names nothing of the plugin's.
    func startCall(named name: String) async -> Bool
    /// Turns the summary of long answers on or off, in this Llamada and the next.
    func setSummarizes(_ on: Bool)
    /// Whether `startCall(named:)` would open a Llamada with `name`.
    func canCall(named name: String) -> Bool
    /// Reads the whole last answer and adds it to the conversation.
    func moreDetail() async
}

/// A plugin that makes new Agentes by voice: «contratar agente en vozkey para …».
protocol CreatesAgents: VozKeyPlugin {
    /// Makes the Agente the text asks for and calls it; false when the text asks for none.
    func createAgentBySpeech(_ text: String) async -> Bool
}
