import Foundation
import Observation

/// What answers the Ayudante: the Pulir model in the app, a fake in tests.
protocol AyudanteModel: AnyObject {
    /// Why it cannot answer now, or nil when it can.
    var unavailableReason: String? { get }
    /// The model's raw reply, or nil when it fails or takes too long.
    func reply(to question: String, instructions: String) async -> String?
}

/// The Pulir model of `PostProcessor`, with the time of a «procesa» answer.
final class PolishAyudanteModel: AyudanteModel {
    var unavailableReason: String? { PostProcessor.shared.unavailableReason }

    func reply(to question: String, instructions: String) async -> String? {
        let post = PostProcessor.shared
        let session = post.makeSession(instructions: instructions + post.model.instructionSuffix)
        return await PostProcessor.respond(to: question, in: session, within: PostProcessor.answerTimeout)
    }
}

/// What the Ayudante said, and the command it proposes, if any, waiting for Ejecutar or Cancelar.
struct AyudanteProposal: Equatable {
    let answer: String
    /// A command of the catalog, with the model's arguments; nil when it only answers.
    let command: VoiceCommand?
    /// How the card names it: the entry's title.
    let title: String?
}

/// «VozKey, ¿cómo pongo música en Spotify?»: a question about the app, answered by the Pulir model
/// from what is enabled now. It may propose one command of the catalog, which runs only once confirmed.
@Observable
final class Ayudante {
    static let shared = Ayudante()

    /// The card on the main screen.
    private(set) var pending: AyudanteProposal?
    private(set) var thinking = false

    @ObservationIgnored var model: any AyudanteModel

    init(model: any AyudanteModel = PolishAyudanteModel()) {
        self.model = model
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-VozKeyAyudanteDemo") { self.model = DemoAyudanteModel() }
        #endif
    }

    /// Asks the model and shows its answer. A command outside `catalog` is dropped: only the answer stays.
    @discardableResult
    func ask(_ question: String, catalog: AyudanteCatalog, english: Bool) async -> AyudanteProposal {
        let proposal: AyudanteProposal
        if question.isEmpty {
            proposal = AyudanteProposal(answer: String(localized: "Dime qué quieres hacer después de «VozKey»."), command: nil, title: nil)
        } else if let reason = model.unavailableReason {
            proposal = AyudanteProposal(answer: String(localized: "El ayudante usa el modelo de Pulir y no está listo: \(reason)."),
                                        command: nil, title: nil)
        } else {
            thinking = true
            let raw = await model.reply(to: question, instructions: catalog.instructions(for: question, english: english))
            thinking = false
            proposal = raw.map { Self.proposal(from: $0, catalog: catalog) }
                ?? AyudanteProposal(answer: String(localized: "El modelo no respondió a tiempo."), command: nil, title: nil)
        }
        pending = proposal
        return proposal
    }

    /// Ejecutar: hands the proposed command to `run` and closes the card. Nothing runs without one.
    func confirm(_ run: (VoiceCommand) async throws -> Void) async throws {
        guard let command = pending?.command else { return cancel() }
        pending = nil
        try await run(command)
    }

    func cancel() { pending = nil }

    // MARK: Parsing

    /// The model's reply as a proposal. Not JSON: the whole reply is the answer. An id that is not in
    /// `catalog`, or a text command without its text, proposes nothing.
    static func proposal(from raw: String, catalog: AyudanteCatalog) -> AyudanteProposal {
        let reply = PostProcessor.dropThinking(raw)
        guard let json = jsonObject(in: reply) else {
            return AyudanteProposal(answer: reply.isEmpty ? String(localized: "No tengo respuesta.") : reply, command: nil, title: nil)
        }
        let answer = (json["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let args = (json["args"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        let entry = (json["command"] as? String).flatMap { catalog.entry($0.trimmingCharacters(in: .whitespaces)) }
        let command = entry?.command(args: args)
        return AyudanteProposal(answer: answer.isEmpty ? (entry?.phrase ?? String(localized: "No tengo respuesta.")) : answer,
                                command: command, title: command == nil ? nil : entry?.title)
    }

    /// The first `{` to the last `}`, as a JSON object: models often wrap it in prose or ```json fences.
    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
              let data = String(text[open...close]).data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: Trigger

    /// «VozKey» as speech recognition writes it: «Voz Key», «Boskey», «voskey», «voz qui», «Voice Key»…
    private static let trigger = #"^\s*[¡¿"«]*(v|b)o(z|s|ice)[\s-]?(k|qu|c)(e[iy]|i|y)\b[\s,.:;!?¡¿]*"#

    /// The question after a leading «VozKey», trimmed; empty when nothing follows the name; nil when
    /// the text does not start with it. Only at the start: «le dije a VozKey…» is dictation.
    static func question(in text: String) -> String? {
        guard let prefix = text.range(of: trigger, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive])
        else { return nil }
        return String(text[prefix.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isTriggered(_ text: String) -> Bool { question(in: text) != nil }

    /// «sí» / «yes» confirms and «no» cancels while the card is up; nil for anything else.
    static func confirmation(_ text: String) -> Bool? {
        let said = VoiceCommand.fold(text)
        if ["si", "sí", "yes", "vale", "ok", "okay", "ejecutar", "ejecuta", "si ejecutalo", "si por favor", "yes please"].contains(said) {
            return true
        }
        if ["no", "cancelar", "cancela", "cancel", "no gracias", "no thanks"].contains(said) { return false }
        return nil
    }
}

#if DEBUG
/// For the Maestro flow: always proposes «intro».
final class DemoAyudanteModel: AyudanteModel {
    /// The main screen asks once per launch.
    nonisolated(unsafe) static var asked = false
    var unavailableReason: String? { nil }
    func reply(to question: String, instructions: String) async -> String? {
        #"{"answer": "Di «intro» al final de la frase.", "command": "enter", "args": {}}"#
    }
}
#endif
