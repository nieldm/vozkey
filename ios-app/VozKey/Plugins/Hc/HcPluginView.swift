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
        ForEach(machines, id: \.name) { machine in
            VStack(alignment: .leading, spacing: 4) {
                Text(machine.name).font(.headline)
                ForEach(machine.agents, id: \.address) { agent in
                    LabeledContent(agent.spokenName, value: HcSpeech.stateWord(agent.status?.state ?? "", english: false))
                        .font(.caption)
                }
            }
        }
    }

    /// The Agentes by machine, the Mac first.
    private var machines: [(name: String, agents: [HcTerminal])] {
        let groups = Dictionary(grouping: plugin.terminals.filter(\.isAgent)) { $0.machine ?? plugin.core }
        return groups.keys.sorted { ($0 == plugin.core ? "" : $0) < ($1 == plugin.core ? "" : $1) }.map { ($0, groups[$0] ?? []) }
    }
}
