import Citadel
import Foundation
import NIOCore
import Testing
import UIKit
@testable import VozKey

/// The settings screens' actions: their states, and SSH and hc errors in plain words.
@MainActor
struct HcSettingsTests {
    struct Odd: Error {}

    @Test func errorsAreMappedToReasons() {
        #expect(HcProblem.from(SSHClientError.allAuthenticationOptionsFailed) == .keyRejected)
        #expect(HcProblem.from(ChannelError.connectTimeout(.seconds(8))) == .macUnreachable)
        #expect(HcProblem.from(NSError(domain: NSPOSIXErrorDomain, code: 61)) == .macUnreachable)
        #expect(HcProblem.from(HcError.hostKeyChanged) == .hostKeyChanged)
        #expect(HcProblem.from(HcError.hcNotFound) == .hcNotFound)
        #expect(HcProblem.from(HcError.closed) == .other(HcError.closed.localizedDescription))
        guard case .other = HcProblem.from(Odd()) else { Issue.record("expected other"); return }
        #expect(HcProblem.keyRejected.reason.contains("authorized_keys"))
    }

    @Test func theKeyIsShortened() {
        #expect(HcKey.abbreviated("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIL9t3 VozKey") == "ssh-ed25519 AAAA…L9t3 VozKey")
        #expect(HcKey.abbreviated("short") == "short")
    }

    /// A plugin on a fake `hc connect`; `answer` gives the result of each method, nil for an error answer.
    /// `sent` sees each request's method and params first.
    func plugin(closeBeforeHello: Bool = false, answer: @escaping (String) -> String? = { _ in "{}" },
                sent: @escaping (String, [String: Any]) -> Void = { _, _ in }) -> (HcPlugin, PluginRegistry) {
        let plugin = HcPlugin(chats: AgentChatStore(directory: nil)) { _, _ in
            let stream = FakeLineStream()
            if closeBeforeHello { stream.close() }
            stream.reply = { line in
                let request = FakeLineStream.request(line)
                sent(request.method, request.params)
                let result = request.method == "hello"
                    ? #"{"generation":1,"version":"0.1","core":{"id":"x","name":"occulus"}}"# : answer(request.method)
                guard let result else {
                    return [#"{"jsonrpc":"2.0","id":\#(request.id),"error":{"code":1,"message":"no","data":{"kind":"not_found"}}}"#]
                }
                return [#"{"jsonrpc":"2.0","id":\#(request.id),"result":\#(result)}"#]
            }
            return stream
        }
        let storage = InMemoryStorage()
        let registry = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                                      secrets: { _ in InMemorySecretStore() })
        registry.setActive(plugin.id, true)
        return (plugin, registry)
    }

    static let list = #"{"seq":1,"terminals":[{"address":"t7","state":"live","labels":{"where":"vozkey / 1"},"status":{"state":"done"}},"#
        + #"{"address":"piepi/t3","state":"live","labels":{},"status":{"state":"working"}}]}"#

    @Test func theConnectionGoesFromNotConfiguredToConnected() async {
        let (plugin, registry) = plugin { _ in Self.list }
        _ = registry
        #expect(plugin.connection == .notConfigured)
        plugin.host = "mac.local"
        plugin.user = "me"
        #expect(plugin.connection == .idle)
        let test = Task { await plugin.testConnection() }
        await Task.yield()
        #expect(plugin.testState == .running)
        await plugin.testConnection() // a second tap while it runs does nothing
        await test.value
        #expect(plugin.testState == .done)
        guard case .connected = plugin.connection else { Issue.record("expected connected"); return }
        #expect(plugin.agentsByMachine.map(\.name) == ["occulus", "piepi"])
    }

    @Test func aShellWithoutHcFailsWithItsReason() async {
        let (plugin, registry) = plugin(closeBeforeHello: true)
        _ = registry
        plugin.host = "mac.local"
        plugin.user = "me"
        await plugin.testConnection()
        #expect(plugin.testState == .failed(.hcNotFound))
        #expect(plugin.connection == .failed(.hcNotFound))
        plugin.host = "other.local"
        #expect(plugin.testState == .idle && plugin.connection == .idle)
    }

    @Test func savingAVoiceNameFailsThenWorks() async {
        var fail = true
        let (plugin, registry) = plugin { method in
            switch method {
            case "terminal.label": fail ? nil : #"{"address":"t7","state":"live","labels":{"voz":"tests"}}"#
            case "terminal.list": Self.list
            default: "{}"
            }
        }
        _ = registry
        plugin.host = "mac.local"
        plugin.user = "me"
        #expect(await plugin.setVoice(name: "tests", timbre: nil, of: "t7") == false)
        guard case .failed = plugin.voiceNameState else { Issue.record("expected failed"); return }
        fail = false
        #expect(await plugin.setVoice(name: "tests", timbre: nil, of: "t7"))
        #expect(plugin.voiceNameState == .idle)
    }

    /// «Guardar» in the Agente's sheet: the name and the «Voz» go as the labels «voz» and «timbre»; Automática removes «timbre».
    @Test func theSheetSavesTheChosenVoiceAsALabel() async {
        var labels: [String: String] = ["voz": "Sofía"]
        var calls: [[String: String]] = []
        let (plugin, registry) = plugin(answer: { method in
            let json = String(decoding: (try? JSONSerialization.data(withJSONObject: labels, options: .sortedKeys)) ?? Data(), as: UTF8.self)
            let terminal = #"{"address":"t7","state":"live","labels":\#(json),"status":{"state":"idle"}}"#
            return method == "terminal.list" ? #"{"terminals":[\#(terminal)]}"# : terminal
        }, sent: { method, params in
            guard method == "terminal.label", let sent = params["labels"] as? [String: String] else { return }
            calls.append(sent)
            for (key, value) in sent { labels[key] = value.isEmpty ? nil : value }
        })
        _ = registry
        plugin.host = "mac.local"
        plugin.user = "me"
        #expect(await plugin.setVoice(name: "Sofía", timbre: .male(1), of: "t7"))
        #expect(calls.last == ["voz": "Sofía", "timbre": "male-1"])
        #expect(plugin.terminals.first?.timbre == .male(1))
        #expect(plugin.terminals.first?.voice == .male(1))
        #expect(await plugin.setVoice(name: "Sofía", timbre: nil, of: "t7"))
        #expect(calls.last == ["voz": "Sofía", "timbre": ""])
        #expect(plugin.terminals.first?.timbre == nil)
        #expect(plugin.terminals.first?.voice == .female(0))
        #expect(plugin.voiceName(.female(1)) == PluginVoice.female(1).name)
    }

    @Test func copyAndForgetAreDoneForAWhile() async throws {
        let (plugin, registry) = plugin()
        _ = registry
        plugin.host = "mac.local"
        plugin.user = "me"
        let pasteboard = UIPasteboard.withUniqueName()
        plugin.copyKey(pasteboard: pasteboard, after: .milliseconds(10))
        #expect(plugin.copyState == .done)
        #expect(pasteboard.string?.hasPrefix("ssh-ed25519 ") == true)
        plugin.forgetHostKey(after: .milliseconds(10))
        #expect(plugin.forgetState == .done)
        try await Task.sleep(for: .milliseconds(100))
        #expect(plugin.copyState == .idle && plugin.forgetState == .idle)
    }
}
