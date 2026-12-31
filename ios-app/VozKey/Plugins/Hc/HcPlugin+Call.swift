import Foundation
import UIKit

/// The Llamada with one Agente: every dictation goes to it, and when it is done or waits for an
/// answer, its last answer is read aloud (summarized when long; «más detalle» reads it whole) and the mic listens again.
/// It continues the Agente's chat (`HcPlugin+Chats`), which keeps every line.
extension HcPlugin {
    /// Calls the terminal at `address` and starts listening: its chat's history first, then a separator for this Llamada.
    func startCall(_ address: String) async {
        guard let terminal = terminals.first(where: { $0.address == address }) else { return }
        let chat = chats.findOrCreate(for: terminal)
        let start = AgentChatMessage(kind: .call)
        chats.append(start, to: chat.id)
        chats.markSeen(chat.id)
        follows[address, default: HcFollow(chat: chat.id)].chat = chat.id
        callTerminal = address
        call = PluginCall(title: terminal.spokenName, status: HcSpeech.stateWord(terminal.status?.state ?? "", english: english),
                          lines: (chat.messages + [start]).map(CallLine.init))
        // It may still work on a message sent before: its answer is read when it comes.
        call?.waiting = follows[address]?.waiting == true
        await context?.listen()
    }

    /// «llamar a Pedro»: the one live Agente (or terminal) that the whole name names; when none does,
    /// the finished Agente made by VozKey with that name, resumed.
    func canCall(named name: String) -> Bool {
        let found = HcSpeech.matches(name, in: terminals)
        return found.count == 1 || (found.isEmpty && resumable(named: name) != nil)
    }

    func startCall(named name: String) async -> Bool {
        let found = HcSpeech.matches(name, in: terminals)
        if found.isEmpty, let chat = resumable(named: name) {
            await call(chat)
            return true
        }
        guard found.count == 1 else { return false }
        await startCall(found[0].address)
        return true
    }

    func say(_ text: String) async {
        guard let address = callTerminal, call != nil, let chat = follows[address]?.chat else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if PluginCall.isMoreDetail(text) { return await moreDetail() }
        if HcSpeech.isReadRequest(text) { return await readAnswer() }
        keep(CallLine(fromUser: true, text: text))
        call?.waiting = true
        expect(address, chat: chat)
        // What is on the screen now was said before this message.
        await markScreen(address)
        do {
            let _: HcSent = try await client().call("terminal.send", HcParams.Send(terminal: address, text: text))
            pollWhileWorking(address)
        } catch {
            call?.waiting = false
            stopWaiting(address)
            keep(CallLine(fromUser: false, text: error.localizedDescription), error: true)
            await context?.reply(error.localizedDescription)
        }
    }

    /// A line of the Llamada, on the screen and in its chat, which stays seen.
    func keep(_ line: CallLine, error: Bool = false) {
        call?.lines.append(line)
        guard let address = callTerminal, let chat = follows[address]?.chat else { return }
        chats.append(AgentChatMessage(line, error: error), to: chat)
        chats.markSeen(chat)
    }

    func setSummarizes(_ on: Bool) {
        PluginCall.summarizesSaved = on
        call?.summarizes = on
    }

    /// Reads the whole last answer, which the screen already shows.
    func moreDetail() async {
        guard let detail = call?.lastDetail else {
            return await context?.reply(english ? "That was the whole answer" : "Esa era toda la respuesta") ?? ()
        }
        await context?.reply(HcSpeech.speakable(String(detail.prefix(Self.detailLimit))), voice: callVoice)
    }

    /// The called Agente's voice, for its own words; what VozKey says about it goes in the voice of «Respuesta hablada».
    var callVoice: PluginVoice? { terminals.first { $0.address == callTerminal }?.voice }

    /// The Agente stays followed: what it says next goes to its chat, silently.
    func hangUp() {
        if let address = callTerminal, let chat = follows[address]?.chat { chats.markSeen(chat) }
        call = nil
        callTerminal = nil
        if UIApplication.shared.applicationState == .background { stopListening() }
    }

    /// The called Agente's status changed: shown, and once it stops working on what was said, its answer is read.
    func callStatusChanged(from old: String?) async {
        guard let address = callTerminal, let terminal = terminals.first(where: { $0.address == address }) else { return }
        let state = terminal.status?.state ?? ""
        call?.status = HcSpeech.stateWord(state, english: english)
        guard call?.waiting == true, state != old, Self.answered(state, after: old) else { return }
        stopWaiting(address)
        call?.waiting = false
        // Every answer since the message; if none was said at all, the last one on the screen as before.
        await addNewAnswers(address, final: true)
        if follows[address]?.answered != true { await readAnswer() }
    }

    /// Reads the called Agente's last answer now: when it answered, or when asked with «lee la respuesta».
    func readAnswer() async {
        guard let address = callTerminal, let terminal = terminals.first(where: { $0.address == address }) else { return }
        let state = terminal.status?.state ?? ""
        call?.waiting = false
        var line: CallLine
        // An answer the chat does not have yet is kept; one it has is only said again.
        var new = false
        // Its own answer in its voice; a notice about it or an error in VozKey's.
        var voice: PluginVoice?
        do {
            let result: HcRead = try await client().call("terminal.read", HcParams.Read(terminal: address, lines: Self.readLines))
            let answer = HcSpeech.lastAnswer(result.text, limit: Self.showLimit)
            if answer.isEmpty {
                line = CallLine(fromUser: false, text: HcSpeech.notice(terminal.status ?? HcStatus(state: state), of: terminal.spokenName,
                                                                       english: english) ?? terminal.spokenName)
            } else {
                line = await spoken(answer)
                let chat = follows[address].flatMap { chats.chat(id: $0.chat) }
                new = chat?.messages.contains { $0.kind == .agent && Self.sameMessage($0.whole, answer) } != true
                voice = terminal.voice
            }
        } catch {
            line = CallLine(fromUser: false, text: error.localizedDescription)
        }
        guard callTerminal == address else { return }
        if new { keep(line) } else { call?.lines.append(line) }
        await context?.reply(HcSpeech.speakable(String(line.text.prefix(Self.detailLimit))), voice: voice)
    }

    /// Two reads of one message: equal, or one starts with the other and that one is long enough to tell.
    /// A message read twice may differ at its end (the screen redraws).
    /// The lines may break elsewhere from one read to the next: the spaces between words do not count.
    static func sameMessage(_ a: String, _ b: String) -> Bool {
        let flat = { (text: String) in text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let (a, b) = (flat(a), flat(b))
        let (short, long) = a.count <= b.count ? (a, b) : (b, a)
        return short == long || (short.count >= 20 && long.hasPrefix(short))
    }

    /// Longer answers are summarized; «más detalle» reads up to `detailLimit`.
    static let summaryThreshold = 280
    static let detailLimit = 3000
    /// What the screen shows of an answer: all of it, short of a runaway one.
    static let showLimit = 100_000
    /// Lines of the called screen read, so a long answer is there whole.
    static let readLines = 1000

    /// A short answer as it is; a long one summarized by the Pulir model, with the whole one kept as detail.
    /// Without a model, the first `summaryThreshold` characters, the rest still in the detail.
    func spoken(_ answer: String) async -> CallLine {
        guard call?.summarizes != false, answer.count > Self.summaryThreshold else { return CallLine(fromUser: false, text: answer) }
        let spoken = HcSpeech.speakable(answer)
        let short = await context?.summarize(spoken) ?? String(spoken.prefix(Self.summaryThreshold)) + "…"
        return CallLine(fromUser: false, text: short, detail: answer)
    }

    /// The called terminal closed: the Llamada ends and says so.
    func callEnded() async {
        guard let name = call?.title else { return }
        hangUp()
        await answer(english ? "\(name) closed, the call ended" : "\(name) se cerró, la llamada terminó")
    }
}
