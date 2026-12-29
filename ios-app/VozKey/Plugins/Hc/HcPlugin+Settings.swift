import Foundation
import UIKit

/// The actions of the settings screens, each with its state in the plugin so a test can follow it.
extension HcPlugin {
    /// The status card's state: not configured until there are a Mac and a user.
    var connection: HcConnection { endpoint == nil ? .notConfigured : phase }

    /// The Agentes by machine, the Mac first.
    var agentsByMachine: [(name: String, agents: [HcTerminal])] {
        let groups = Dictionary(grouping: terminals.filter(\.isAgent)) { $0.machine ?? core }
        return groups.keys.sorted { ($0 == core ? "" : $0) < ($1 == core ? "" : $1) }.map { ($0, groups[$0] ?? []) }
    }

    /// «Probar conexión» and «Reintentar»: connects again and lists the terminals. A second call while it runs does nothing.
    func testConnection() async {
        guard !testState.isRunning, endpoint != nil else { return }
        testState = .running
        phase = .connecting
        rpc?.close()
        rpc = nil
        do {
            let result: HcList = try await client().call("terminal.list", HcParams.Empty())
            terminals = result.terminals
            listen()
            testState = .done
            phase = .connected(at: Date())
        } catch {
            let problem = HcProblem.from(error)
            testState = .failed(problem)
            phase = .failed(problem)
        }
    }

    /// «Copiar clave»: done for two seconds, then back to idle.
    func copyKey(pasteboard: UIPasteboard = .general, after delay: Duration = .seconds(2)) {
        guard let key = publicKey else { return }
        pasteboard.string = key
        copyState = .done
        Task {
            try? await Task.sleep(for: delay)
            if copyState == .done { copyState = .idle }
        }
    }

    /// «Olvidar huella del Mac»: the next connection trusts the Mac's host key again.
    func forgetHostKey(after delay: Duration = .seconds(2)) {
        guard !forgetState.isRunning, let secrets = context?.secrets, let endpoint else { return }
        do {
            try HostKeyPins(secrets: secrets).forget(host: endpoint.host, port: endpoint.port)
            forgetState = .done
            testState = .idle
            if case .failed(.hostKeyChanged) = phase { phase = .idle }
            Task {
                try? await Task.sleep(for: delay)
                if forgetState == .done { forgetState = .idle }
            }
        } catch {
            forgetState = .failed(HcProblem.from(error))
        }
    }

    /// What the app's voice calls `voice` now, for the sheet's «Voz»: Kitten's names, or «Femenina 1».
    func voiceName(_ voice: PluginVoice) -> String { context?.voiceName(voice) ?? voice.name }

    /// Gives a terminal its «Nombre para la voz» (label «voz»; blank removes it) and its «Voz» (label «timbre»;
    /// nil, Automática, removes it). True when it worked.
    @discardableResult
    func setVoice(name: String, timbre: PluginVoice?, of terminal: String) async -> Bool {
        guard !voiceNameState.isRunning else { return false }
        voiceNameState = .running
        do {
            let _: HcTerminal = try await client().call("terminal.label", HcParams.Label.voice(terminal, name, timbre: timbre))
            await refresh()
            voiceNameState = .idle
            return true
        } catch {
            voiceNameState = .failed(HcProblem.from(error))
            return false
        }
    }
}
