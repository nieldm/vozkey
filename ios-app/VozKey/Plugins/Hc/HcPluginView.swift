import SwiftUI
import UIKit

extension HcPlugin {
    func settingsView() -> AnyView { AnyView(HcPluginView(plugin: self)) }
}

/// The Mac to reach (a LAN or Tailscale name, the account, the port), this iPhone's public key
/// for its `authorized_keys`, «Probar conexión» and the Agentes by machine.
private struct HcPluginView: View {
    @Bindable var plugin: HcPlugin
    @State private var testing = false
    @State private var copied = false

    var body: some View {
        TextField("Mac (nombre en la red o en Tailscale)", text: $plugin.host)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            .accessibilityIdentifier("hcHost")
        TextField("Usuario del Mac", text: $plugin.user)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .accessibilityIdentifier("hcUser")
        LabeledContent("Puerto SSH") {
            TextField("22", value: $plugin.port, format: .number.grouping(.never))
                .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .accessibilityIdentifier("hcPort")
        }
        if let key = plugin.publicKey {
            VStack(alignment: .leading, spacing: 6) {
                Text("Clave de este iPhone").font(.caption).foregroundStyle(.secondary)
                Text(key).font(.caption.monospaced()).textSelection(.enabled)
                    .accessibilityIdentifier("hcPublicKey")
                Text("Pégala en ~/.ssh/authorized_keys del Mac y activa «Inicio de sesión remoto» en Ajustes del Sistema > General > Compartir.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button(copied ? "Copiada" : "Copiar clave", systemImage: copied ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.string = key
                copied = true
            }
            .accessibilityIdentifier("hcCopyKey")
        }
        Button("Probar conexión", systemImage: "bolt.horizontal") {
            testing = true
            Task {
                await plugin.testConnection()
                testing = false
            }
        }
        .disabled(plugin.endpoint == nil || testing)
        .accessibilityIdentifier("hcTest")
        if let status = plugin.connectionStatus {
            Text(status).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("hcStatus")
        }
        Button("Olvidar huella del Mac", systemImage: "key.slash") { plugin.forgetHostKey() }
            .disabled(plugin.endpoint == nil)
            .accessibilityIdentifier("hcForgetHostKey")
        if !machines.isEmpty { footer }
        ForEach(machines, id: \.name) { machine in
            VStack(alignment: .leading, spacing: 4) {
                Text(machine.name).font(.headline)
                ForEach(machine.agents, id: \.address) { agent in
                    LabeledContent(agent.spokenName, value: HcSpeech.stateWord(agent.status?.state ?? "", english: false))
                        .font(.caption)
                    VoiceNameField(plugin: plugin, agent: agent)
                    if let hueco = plugin.clashes[agent.address] {
                        Label("«dile a \(agent.spokenName)» va al hueco «\(hueco)»: di «dile al agente \(agent.spokenName)» o dale otro nombre para la voz",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption).accessibilityIdentifier("hcClash-\(agent.address)")
                    }
                }
            }
        }
    }

    private var footer: some View {
        Text("Desde el Mac: hc label t7 voz=tests").font(.caption).foregroundStyle(.secondary)
    }

    /// The Agentes by machine, the Mac first.
    private var machines: [(name: String, agents: [HcTerminal])] {
        let groups = Dictionary(grouping: plugin.terminals.filter(\.isAgent)) { $0.machine ?? plugin.core }
        return groups.keys.sorted { ($0 == plugin.core ? "" : $0) < ($1 == plugin.core ? "" : $1) }.map { ($0, groups[$0] ?? []) }
    }
}

/// «Nombre para la voz» of one Agente: saved as its label «voz» when the field is submitted.
private struct VoiceNameField: View {
    let plugin: HcPlugin
    let agent: HcTerminal
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        TextField("Nombre para la voz", text: $name)
            .textInputAutocapitalization(.never).autocorrectionDisabled().font(.caption)
            .onAppear { name = agent.voiceName ?? "" }
            .onSubmit { Task { error = await plugin.setVoiceName(name, of: agent.address) } }
            .accessibilityIdentifier("hcVoiceName-\(agent.address)")
        if let error { Text(error).font(.caption).foregroundStyle(.red) }
    }
}
