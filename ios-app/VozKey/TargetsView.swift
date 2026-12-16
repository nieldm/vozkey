import SwiftUI

/// Renders the targets exactly as the board notifies them; every change is a command.
struct TargetsView: View {
    let link: VozKeyLink
    @State private var error: String?

    private typealias P = VozKeyProtocol

    var body: some View {
        List {
            if link.targets.isEmpty {
                Text(link.state == .ready ? "Esperando a la placa…" : "VozKey no está conectado")
                    .foregroundStyle(.secondary)
            } else {
                Section("Escribir en") {
                    Picker("Destino", selection: activeBinding) {
                        Text("Todos (broadcast)").tag(P.broadcastTarget)
                        ForEach(link.targets) { t in
                            Text(title(t)).tag(t.id)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("targetPicker")
                }
                ForEach(link.targets) { t in
                    Section(title(t)) { slotRows(t) }
                }
            }
            if link.status?.pairingOpen == true {
                Text("Emparejamiento abierto")
                    .foregroundStyle(.orange)
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.footnote)
            }
        }
        .navigationTitle("Destinos")
    }

    @ViewBuilder
    private func slotRows(_ t: P.Target) -> some View {
        Label(stateText(t), systemImage: t.connected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(t.connected ? .green : .secondary)
        Picker("Distribución", selection: Binding(
            get: { t.layout ?? .es },
            set: { send(P.setLayout(slot: t.id, $0)) }
        )) {
            Text("US").tag(P.Layout.us)
            Text("ES").tag(P.Layout.es)
        }
        .pickerStyle(.segmented)
        Toggle("Modo chat", isOn: Binding(
            get: { t.chat },
            set: { send(P.setChatMode(slot: t.id, $0)) }
        ))
        if !t.isUSB {
            Button("Emparejar nuevo") { send(P.pairNew(slot: t.id)) }
            if t.paired {
                Button("Olvidar", role: .destructive) { send(P.forget(slot: t.id)) }
            }
        }
    }

    private var activeBinding: Binding<UInt8> {
        Binding(
            get: { link.status?.activeTarget ?? P.broadcastTarget },
            set: { send(P.setTarget($0)) }
        )
    }

    private func title(_ t: P.Target) -> String {
        let base = t.isUSB ? "USB" : "Hueco \(t.id + 1)"
        return t.name.isEmpty ? base : "\(base) · \(t.name)"
    }

    private func stateText(_ t: P.Target) -> String {
        if t.connected { return "Conectado" }
        if t.isUSB { return "Desconectado" }
        return t.paired ? "Emparejado, sin conexión" : "Libre"
    }

    private func send(_ data: Data) {
        Task {
            do {
                try await link.send(command: data)
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
