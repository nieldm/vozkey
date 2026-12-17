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
            Section {
                if let status = link.status, status.pairingOpen {
                    PairingCountdown(status: status)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("pairingCountdown")
                } else {
                    Button("Emparejar equipo nuevo") { send(P.openPairing()) }
                        .disabled(link.state != .ready)
                        .accessibilityIdentifier("openPairing")
                }
            } footer: {
                Text("Abre el emparejamiento 60 s; el equipo nuevo ocupa el primer hueco libre.")
            }
            if let error {
                Text(error).foregroundStyle(.red).font(.footnote)
            }
        }
        .navigationTitle("Destinos")
    }

    @ViewBuilder
    private func slotRows(_ t: P.Target) -> some View {
        TargetIdentityRows(target: t, send: send)
        Label(stateText(t), systemImage: t.connected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(t.connected ? .green : .secondary)
        if let app = link.focus[t.id] {
            Label("En foco: \(app)", systemImage: "macwindow")
                .accessibilityIdentifier("focus\(t.id)")
        }
        Picker("Distribución", selection: Binding(
            get: { t.layout ?? .es },
            set: { send(P.setLayout(slot: t.id, $0)) }
        )) {
            Text("ES").tag(P.Layout.es)
            Text("US").tag(P.Layout.us)
            Text("US Mac").tag(P.Layout.usMac)
        }
        .pickerStyle(.segmented)
        Toggle("Modo chat", isOn: Binding(
            get: { t.chat },
            set: { send(P.setChatMode(slot: t.id, $0)) }
        ))
        if !t.isUSB {
            if t.paired && !t.connected {
                Button("Despertar") { send(P.wake(slot: t.id)) }
                    .accessibilityIdentifier("wake-\(t.id)")
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Solo al despertar", isOn: Binding(
                    get: { t.wakeOnly },
                    set: { send(P.setWakeOnly(slot: t.id, $0)) }
                ))
                .accessibilityIdentifier("wakeOnly-\(t.id)")
                Text("No se conecta sola; VozKey la despierta cuando le dictas. Útil para la Steam Deck.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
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

    private func title(_ t: P.Target) -> String { t.label }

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

/// Name and icon editors. Shown values come from the board; a draft lives only while typing.
private struct TargetIdentityRows: View {
    let target: VozKeyProtocol.Target
    let send: (Data) -> Void

    @State private var nameDraft: String?
    @State private var iconDraft: String?
    @FocusState private var focus: Field?

    private enum Field { case name, icon }
    private typealias P = VozKeyProtocol
    static let picks = ["🎮", "💻", "🖥️", "📱", "🎧", "📺", "⌨️", "🕹️", "🍎", "🪟", "🐧", "🏠", "💼", "🎵"]

    var body: some View {
        TextField("Nombre", text: Binding(
            get: { nameDraft ?? target.name },
            set: { nameDraft = $0 }
        ), prompt: Text(target.isUSB ? "USB" : "Hueco \(target.id + 1)"))
        .focused($focus, equals: .name)
        .submitLabel(.done)
        .onSubmit(commitName)
        .onChange(of: focus) { old, _ in
            if old == .name { commitName() }
            if old == .icon { commitIcon() }
        }
        .accessibilityIdentifier("name-\(target.id)")

        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
            ForEach(Self.picks, id: \.self) { emoji in
                Button { send(P.setIcon(slot: target.id, emoji)) } label: {
                    Text(emoji)
                        .font(.title2)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(target.icon == emoji ? Color.accentColor.opacity(0.25) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Icono \(emoji)")
            }
        }
        HStack {
            TextField("Otro emoji", text: Binding(
                get: { iconDraft ?? (Self.picks.contains(target.icon) ? "" : target.icon) },
                set: { iconDraft = $0 }
            ))
            .focused($focus, equals: .icon)
            .submitLabel(.done)
            .onSubmit(commitIcon)
            if !target.icon.isEmpty {
                Button("Quitar icono") { send(P.setIcon(slot: target.id, "")) }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func commitName() {
        guard let draft = nameDraft else { return }
        nameDraft = nil
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != target.name { send(P.setName(slot: target.id, trimmed)) }
    }

    private func commitIcon() {
        guard let draft = iconDraft else { return }
        iconDraft = nil
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != target.icon { send(P.setIcon(slot: target.id, trimmed)) }
    }
}

/// "Emparejamiento abierto · Ns". The board's byte 7 is the truth; between
/// notifications the number ticks down locally for display only.
struct PairingCountdown: View {
    let status: VozKeyProtocol.Status
    @State private var receivedAt = Date()

    var body: some View {
        TimelineView(.periodic(from: receivedAt, by: 1)) { context in
            let elapsed = Int(context.date.timeIntervalSince(receivedAt))
            let left = max(0, Int(status.pairingSecondsLeft) - elapsed)
            Label("Emparejamiento abierto · \(left)s", systemImage: "antenna.radiowaves.left.and.right")
                .monospacedDigit()
        }
        .onChange(of: status, initial: true) { receivedAt = Date() }
    }
}
