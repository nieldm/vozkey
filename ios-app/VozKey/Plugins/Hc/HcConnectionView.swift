import SwiftUI

/// «Conexión»: the Mac to reach (a LAN or Tailscale name, the account, the port), this iPhone's
/// key for its `authorized_keys`, «Probar conexión» and, last, «Olvidar huella del Mac».
struct HcConnectionView: View {
    @Bindable var plugin: HcPlugin
    @State private var confirmingForget = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Mac") {
                    TextField("nombre en la red o en Tailscale", text: $plugin.host)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("hcHost")
                }
                LabeledContent("Usuario") {
                    TextField("usuario del Mac", text: $plugin.user)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("hcUser")
                }
                LabeledContent("Puerto") {
                    TextField("22", value: $plugin.port, format: .number.grouping(.never))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("hcPort")
                }
            } header: {
                Text("Mac")
            } footer: {
                Text("Su nombre en la red o en Tailscale. En el Mac activa «Inicio de sesión remoto» en Ajustes del Sistema › General › Compartir.")
            }
            if let key = plugin.publicKey {
                Section {
                    Text(HcKey.abbreviated(key)).font(.caption.monospaced())
                        .accessibilityIdentifier("hcPublicKey")
                    Button(plugin.copyState == .done ? "Copiada" : "Copiar clave",
                           systemImage: plugin.copyState == .done ? "checkmark" : "doc.on.doc") { plugin.copyKey() }
                        .foregroundStyle(plugin.copyState == .done ? .green : .accentColor)
                        .accessibilityIdentifier("hcCopyKey")
                } header: {
                    Text("Clave de este iPhone")
                } footer: {
                    Text("Pégala en ~/.ssh/authorized_keys del Mac.")
                }
            }
            Section {
                testButton
                testResult
            }
            Section {
                forgetButton
            } footer: {
                Text("Solo si cambiaste de Mac o lo reinstalaste.")
            }
        }
        .navigationTitle("Conexión")
        .alert("¿Olvidar la huella del Mac?", isPresented: $confirmingForget) {
            Button("Olvidar", role: .destructive) { plugin.forgetHostKey() }
                .accessibilityIdentifier("hcForgetHostKeyConfirm")
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("La próxima conexión confiará en la huella que presente el Mac.")
        }
    }

    @ViewBuilder private var testButton: some View {
        if plugin.testState.isRunning {
            HStack(spacing: 8) {
                ProgressView()
                Text("Probando conexión…").foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("hcTesting")
        } else {
            Button("Probar conexión", systemImage: "bolt.horizontal") { Task { await plugin.testConnection() } }
                .disabled(plugin.endpoint == nil)
                .accessibilityIdentifier("hcTest")
        }
    }

    @ViewBuilder private var testResult: some View {
        switch plugin.testState {
        case .done:
            let agents = plugin.terminals.filter(\.isAgent).count
            Label("Conectado a \(plugin.core) · \(agents) Agentes · huella guardada", systemImage: "checkmark.circle.fill")
                .font(.footnote).foregroundStyle(.green)
                .accessibilityIdentifier("hcTestResult")
        case .failed(let problem):
            Label(problem.reason, systemImage: "xmark.octagon.fill")
                .font(.footnote).foregroundStyle(.red)
                .accessibilityIdentifier("hcTestResult")
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var forgetButton: some View {
        switch plugin.forgetState {
        case .done:
            Label("Huella olvidada", systemImage: "checkmark").foregroundStyle(.green)
                .accessibilityIdentifier("hcForgetHostKeyDone")
        default:
            Button("Olvidar huella del Mac", systemImage: "key.slash", role: .destructive) { confirmingForget = true }
                .disabled(plugin.endpoint == nil)
                .accessibilityIdentifier("hcForgetHostKey")
            if case .failed(let problem) = plugin.forgetState {
                Text(problem.reason).font(.footnote).foregroundStyle(.red)
            }
        }
    }
}
