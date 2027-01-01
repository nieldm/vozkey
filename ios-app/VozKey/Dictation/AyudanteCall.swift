import Foundation
import Observation

/// The Llamada with VozKey itself: what is said goes to the Ayudante without its name in front, each
/// answer is read, and the mic listens again, until «colgar». It continues VozKey's chat (`AyudanteChatStore`),
/// which keeps every line; what is written there is answered there, without a word aloud.
@Observable
final class AyudanteCall: TakesCalls {
    static let shared = AyudanteCall()

    private(set) var call: PluginCall?
    let ayudante: Ayudante
    let chat: AyudanteChatStore
    /// Working on something written in the chat.
    private(set) var thinking = false
    /// Does what is asked and gives the answer; the main screen wires it.
    @ObservationIgnored var answer: (String) async -> String? = { _ in nil }
    /// The same without a word aloud, for what is written in the chat: a «sí» it needs comes from its card.
    @ObservationIgnored var answerQuietly: (String) async -> String? = { _ in nil }
    /// Ejecutar on the command it proposed, run as in the Llamada; the main screen wires it.
    @ObservationIgnored var runProposal: () -> Void = {}
    /// Says an answer and listens again; the main screen wires it.
    @ObservationIgnored var reply: (String) async -> Void = { _ in }
    /// Said and not answered yet: one request runs at a time, in order.
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var work: Task<Void, Never>?

    init(ayudante: Ayudante = .shared, chat: AyudanteChatStore = .shared) {
        self.ayudante = ayudante
        self.chat = chat
    }

    /// The chat's history first, then a separator for this Llamada. The Ayudante remembers no more than before.
    func start() {
        guard call == nil else { return }
        ayudante.cancel()
        ayudante.memory.held = true
        chat.append(AgentChatMessage(kind: .call))
        chat.markSeen()
        call = PluginCall(title: "VozKey", status: String(localized: "En llamada"), lines: chat.messages.map(CallLine.init))
        // Its server may be asleep: it wakes while the first question is said.
        Task { [ayudante] in _ = await ayudante.model.wake() }
    }

    /// Returns at once: the mic may go on meanwhile, for «parar» or the next thing.
    func say(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // «VozKey, …» out of habit is the same request.
        let asked = Ayudante.question(in: text) ?? text
        guard call != nil, !asked.isEmpty else { return }
        keep(CallLine(fromUser: true, text: asked))
        call?.waiting = true
        queue.append(asked)
        guard work == nil else { return }
        work = Task { [weak self] in await self?.answerAll() }
    }

    private func answerAll() async {
        while !Task.isCancelled, !queue.isEmpty {
            let said = await answer(queue.removeFirst())
            // Hung up meanwhile: this answer belongs to no Llamada, or to an older one.
            guard !Task.isCancelled else {
                if call == nil { ayudante.cancel() }
                return
            }
            call?.waiting = !queue.isEmpty
            guard let said else { continue }
            keep(CallLine(fromUser: false, text: said))
            await reply(said)
        }
        if !Task.isCancelled { work = nil }
    }

    /// A line of the Llamada, also in the chat, seen as it is said.
    private func keep(_ line: CallLine) {
        call?.lines.append(line)
        chat.append(AgentChatMessage(line))
        chat.markSeen()
    }

    /// Written in the chat outside a Llamada: kept there with its answer, which is not said. «sí» or «no»
    /// answers the command it proposed. False when nothing was asked: empty, or still on the last one.
    @discardableResult
    func write(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let asked = Ayudante.question(in: text) ?? text
        guard call == nil, !thinking, !ayudante.running, !asked.isEmpty else { return false }
        chat.append(AgentChatMessage(kind: .user, text: asked))
        chat.markSeen()
        if ayudante.pending?.command != nil, let yes = Ayudante.confirmation(asked) {
            if yes { runProposal() } else { ayudante.cancel() }
            return true
        }
        thinking = true
        let said = await answerQuietly(asked)
        thinking = false
        if let said { chat.append(AgentChatMessage(kind: .agent, text: said)) }
        return true
    }

    /// Ends the Llamada and whatever the Ayudante was doing. What already went out stays.
    func hangUp() {
        guard call != nil else { return }
        call = nil
        queue = []
        work?.cancel()
        work = nil
        ayudante.stop()
        ayudante.cancel()
        ayudante.memory.held = false
    }
}
