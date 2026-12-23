import Foundation

/// The Llamada with one Agente: every dictation goes to it, and when it is done or waits for an
/// answer, its last answer is read aloud and the mic listens again.
extension HcPlugin {
    /// Calls the terminal at `address` and starts listening.
    func startCall(_ address: String) async {
        guard let terminal = terminals.first(where: { $0.address == address }) else { return }
        callTerminal = address
        call = PluginCall(title: terminal.spokenName, status: HcSpeech.stateWord(terminal.status?.state ?? "", english: english))
        await context?.listen()
    }

    func say(_ text: String) async {
        guard let terminal = callTerminal, call != nil else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        call?.lines.append(CallLine(fromUser: true, text: text))
        call?.waiting = true
        do {
            let _: HcSent = try await client().call("terminal.send", HcParams.Send(terminal: terminal, text: text))
        } catch {
            call?.waiting = false
            call?.lines.append(CallLine(fromUser: false, text: error.localizedDescription))
            await context?.reply(error.localizedDescription)
        }
    }

    func hangUp() {
        call = nil
        callTerminal = nil
    }

    /// The called Agente's status changed: shown, and once it stops working on what was said, its answer is read.
    func callStatusChanged(from old: String?) async {
        guard let address = callTerminal, let terminal = terminals.first(where: { $0.address == address }) else { return }
        let state = terminal.status?.state ?? ""
        call?.status = HcSpeech.stateWord(state, english: english)
        guard call?.waiting == true, state != old, ["done", "blocked", "error"].contains(state) else { return }
        call?.waiting = false
        let text: String
        do {
            let result: HcRead = try await client().call("terminal.read", HcParams.Read(terminal: address))
            let answer = HcSpeech.lastAnswer(result.text)
            text = answer.isEmpty ? (HcSpeech.notice(terminal.status ?? HcStatus(state: state), of: terminal.spokenName, english: english)
                                     ?? terminal.spokenName) : answer
        } catch {
            text = error.localizedDescription
        }
        guard callTerminal == address else { return }
        call?.lines.append(CallLine(fromUser: false, text: text))
        await context?.reply(text)
    }

    /// The called terminal closed: the Llamada ends and says so.
    func callEnded() async {
        guard let name = call?.title else { return }
        hangUp()
        await answer(english ? "\(name) closed, the call ended" : "\(name) se cerró, la llamada terminó")
    }
}
