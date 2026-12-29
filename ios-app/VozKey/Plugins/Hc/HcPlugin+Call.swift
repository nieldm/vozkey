import Foundation

/// The Llamada with one Agente: every dictation goes to it, and when it is done or waits for an
/// answer, its last answer is read aloud (summarized when long; «más detalle» reads it whole) and the mic listens again.
extension HcPlugin {
    /// Calls the terminal at `address` and starts listening.
    func startCall(_ address: String) async {
        guard let terminal = terminals.first(where: { $0.address == address }) else { return }
        callTerminal = address
        callHeard = []
        callAnswered = false
        call = PluginCall(title: terminal.spokenName, status: HcSpeech.stateWord(terminal.status?.state ?? "", english: english))
        await context?.listen()
    }

    /// «llamar a Pedro»: the one live Agente (or terminal) that the whole name names.
    func canCall(named name: String) -> Bool { HcSpeech.matches(name, in: terminals).count == 1 }

    func startCall(named name: String) async -> Bool {
        let found = HcSpeech.matches(name, in: terminals)
        guard found.count == 1 else { return false }
        await startCall(found[0].address)
        return true
    }

    func say(_ text: String) async {
        guard let terminal = callTerminal, call != nil else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if PluginCall.isMoreDetail(text) { return await moreDetail() }
        if HcSpeech.isReadRequest(text) { return await readAnswer() }
        call?.lines.append(CallLine(fromUser: true, text: text))
        call?.waiting = true
        callAnswered = false
        // What is on the screen now was said before this message.
        if let screen: HcRead = try? await client().call("terminal.read", HcParams.Read(terminal: terminal, lines: Self.readLines)) {
            callHeard.formUnion(HcSpeech.answers(screen.text, limit: Self.showLimit))
        }
        do {
            let _: HcSent = try await client().call("terminal.send", HcParams.Send(terminal: terminal, text: text))
            pollWhileWorking(terminal)
        } catch {
            call?.waiting = false
            call?.lines.append(CallLine(fromUser: false, text: error.localizedDescription))
            await context?.reply(error.localizedDescription)
        }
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

    func hangUp() {
        call = nil
        callTerminal = nil
        callPoll?.cancel()
        callPoll = nil
    }

    /// Every few seconds while the Agente works, says the answers it finished on the way: each one
    /// that something follows, a tool call or the working line, since the last may still be growing.
    func pollWhileWorking(_ address: String) {
        callPoll?.cancel()
        callPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, !Task.isCancelled, self.callTerminal == address, self.call?.waiting == true else { return }
                await self.sayNewAnswers(final: false)
            }
        }
    }

    /// Says the answers on the called screen not said yet. `final`: the Agente answered, so the last one is whole too.
    /// False when there was none to say.
    @discardableResult
    private func sayNewAnswers(final: Bool) async -> Bool {
        guard let address = callTerminal,
              let result: HcRead = try? await client().call("terminal.read", HcParams.Read(terminal: address, lines: Self.readLines)) else { return false }
        let answers = final ? HcSpeech.answers(result.text, limit: Self.showLimit)
            : HcSpeech.finishedAnswers(result.text, limit: Self.showLimit)
        // A message read twice may differ at its end (the screen redraws): one that starts like
        // a message already said, or that one starts like, was said.
        let new = answers.filter { answer in !callHeard.contains { Self.sameMessage(answer, $0) } }
        for answer in new {
            callHeard.insert(answer)
            callAnswered = true
            let line = await spoken(answer)
            guard callTerminal == address else { return true }
            call?.lines.append(line)
            await context?.reply(HcSpeech.speakable(String(line.text.prefix(Self.detailLimit))), voice: callVoice)
        }
        return !new.isEmpty
    }

    /// The called Agente's status changed: shown, and once it stops working on what was said, its answer is read.
    func callStatusChanged(from old: String?) async {
        guard let address = callTerminal, let terminal = terminals.first(where: { $0.address == address }) else { return }
        let state = terminal.status?.state ?? ""
        call?.status = HcSpeech.stateWord(state, english: english)
        // It answered: done, blocked or failed, or back to idle after working (some Agentes never say done).
        let answered = ["done", "blocked", "error"].contains(state) || (state == "idle" && old == "working")
        guard call?.waiting == true, state != old, answered else { return }
        callPoll?.cancel()
        call?.waiting = false
        // Every answer since the message; if none was said at all, the last one on the screen as before.
        await sayNewAnswers(final: true)
        if !callAnswered { await readAnswer() }
    }

    /// Reads the called Agente's last answer now: when it answered, or when asked with «lee la respuesta».
    func readAnswer() async {
        guard let address = callTerminal, let terminal = terminals.first(where: { $0.address == address }) else { return }
        let state = terminal.status?.state ?? ""
        call?.waiting = false
        var line: CallLine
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
                voice = terminal.voice
            }
        } catch {
            line = CallLine(fromUser: false, text: error.localizedDescription)
        }
        guard callTerminal == address else { return }
        call?.lines.append(line)
        await context?.reply(HcSpeech.speakable(String(line.text.prefix(Self.detailLimit))), voice: voice)
    }

    /// Two reads of one message: equal, or one starts with the other and that one is long enough to tell.
    static func sameMessage(_ a: String, _ b: String) -> Bool {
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
    private func spoken(_ answer: String) async -> CallLine {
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
