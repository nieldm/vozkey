import SwiftUI

/// One target's settings: name and icon, how it types, and its connection. Shows the board's
/// current values; every change is a command.
struct TargetEditor: View {
    let link: any BoardLink
    let id: UInt8
    @State private var error: String?
    @State private var confirmingForget = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    private typealias P = VozKeyProtocol

    var body: some View {
        Group {
            if let t = link.targets.first(where: { $0.id == id }) {
                form(t)
            } else {
                ContentUnavailableView("Sin datos de la placa", systemImage: "antenna.radiowaves.left.and.right.slash")
            }
        }
        .themedScreen()
    }

    private func form(_ t: P.Target) -> some View {
        List {
            Section("Nombre e icono") {
                TargetIdentityRows(target: t, send: send)
            }
            .themedRow()
            if t.isNetworkMac { networkMac(t) } else { writing(t) }
            if !t.isUSB && !t.isNetworkMac {
                connection(t)
            }
            if let error {
                Text(error).foregroundStyle(theme.palette.recording).font(theme.fonts.caption)
                    .themedRow()
            }
        }
        .navigationTitle(t.label)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Olvidar \(t.label)?", isPresented: $confirmingForget, titleVisibility: .visible) {
            Button("Olvidar", role: .destructive) {
                send(P.forget(slot: t.id))
                dismiss()
            }
        } message: {
            Text("La placa borra el emparejamiento. Para volver a usarlo, emparéjalo de nuevo.")
        }
    }

    /// The Mac por la red types Unicode itself, so it has no Distribución; the rest is the board's.
    private func networkMac(_ t: P.Target) -> some View {
        Section {
            chatMode(t)
        } header: {
            Text("Escritura")
        } footer: {
            Text("""
                Por la red el Mac teclea el texto tal cual, sin Distribución. No tiene Mando, ni despertar, ni huecos: \
                eso lo hace la placa. Para dejar de usarlo, olvídalo en Ajustes › Mac por la red.
                """)
                .accessibilityIdentifier("networkMacLimits")
        }
        .themedRow()
    }

    private func writing(_ t: P.Target) -> some View {
        Section("Escritura") {
            Picker("Distribución", selection: Binding(
                get: { t.layout ?? .es },
                set: { send(P.setLayout(slot: t.id, $0)) }
            )) {
                Text("ES").tag(P.Layout.es)
                Text("US").tag(P.Layout.us)
                Text("US Mac").tag(P.Layout.usMac)
            }
            .pickerStyle(.segmented)
            chatMode(t)
        }
        .themedRow()
    }

    private func chatMode(_ t: P.Target) -> some View {
        Toggle("Modo chat", isOn: Binding(
            get: { t.chat },
            set: { send(P.setChatMode(slot: t.id, $0)) }
        ))
    }

    @ViewBuilder
    private func connection(_ t: P.Target) -> some View {
        Section {
            LabeledContent("Estado", value: t.connected ? String(localized: "Conectado") : String(localized: "Dormido"))
            if !t.connected {
                Button("Despertar") { send(P.wake(slot: t.id)) }
                    .accessibilityIdentifier("wake-\(t.id)")
            }
            Toggle("Solo al despertar", isOn: Binding(
                get: { t.wakeOnly },
                set: { send(P.setWakeOnly(slot: t.id, $0)) }
            ))
            .accessibilityIdentifier("wakeOnly-\(t.id)")
        } header: {
            Text("Conexión")
        } footer: {
            Text("Solo al despertar: no se conecta sola, VozKey la despierta cuando le dictas. Útil para la Steam Deck.")
        }
        .themedRow()
        Section {
            Toggle("Mando", isOn: Binding(
                get: { !t.mandoOff },
                set: { send(P.setMando(slot: t.id, $0)) }
            ))
            .accessibilityIdentifier("mando-\(t.id)")
        } footer: {
            Text("Apagado, el equipo solo ve el teclado de VozKey. Al cambiarlo, el teclado se reconecta un momento.")
        }
        .themedRow()
        Section {
            Button("Emparejar de nuevo en este hueco") { send(P.pairNew(slot: t.id)) }
            Button("Olvidar", role: .destructive) { confirmingForget = true }
                .accessibilityIdentifier("forget-\(t.id)")
        }
        .themedRow()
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
        ), prompt: Text(VozKeyProtocol.Target.title(target.id)))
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
