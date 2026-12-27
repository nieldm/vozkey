import Foundation
import Observation

/// The Llamada with VozKey itself: what is said goes to the Ayudante without its name in front, each
/// answer is read, and the mic listens again, until «colgar».
@Observable
final class AyudanteCall: TakesCalls {
    static let shared = AyudanteCall()

    private(set) var call: PluginCall?
    let ayudante: Ayudante
    /// Does what is asked and gives the answer; the main screen wires it.
    @ObservationIgnored var answer: (String) async -> String? = { _ in nil }
    /// Says an answer and listens again; the main screen wires it.
    @ObservationIgnored var reply: (String) async -> Void = { _ in }
    /// Said and not answered yet: one request runs at a time, in order.
    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var work: Task<Void, Never>?

    init(ayudante: Ayudante = .shared) { self.ayudante = ayudante }

    func start() {
        guard call == nil else { return }
        ayudante.cancel()
        ayudante.memory.held = true
        call = PluginCall(title: "VozKey", status: String(localized: "En llamada"))
    }

    /// Returns at once: the mic may go on meanwhile, for «parar» or the next thing.
    func say(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // «VozKey, …» out of habit is the same request.
        let asked = Ayudante.question(in: text) ?? text
        guard call != nil, !asked.isEmpty else { return }
        call?.lines.append(CallLine(fromUser: true, text: asked))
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
            call?.lines.append(CallLine(fromUser: false, text: said))
            await reply(said)
        }
        if !Task.isCancelled { work = nil }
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
