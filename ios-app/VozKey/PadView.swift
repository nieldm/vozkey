import SwiftUI

/// A grid of buttons that run actions on the active target, like a Stream Deck.
/// Buttons tied to an app show only while that app is in focus.
struct PadView: View {
    let link: VozKeyLink
    let focus: String?
    @Bindable var store: PadStore
    @Environment(\.theme) private var theme
    @State private var editing = false
    @State private var status = ""
    @State private var editingID: PadButton.ID?

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        ScrollView {
            if let focus {
                Label("En foco: \(focus)", systemImage: "macwindow")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(editing ? store.items : PadStore.visible(store.items, focus: focus)) { button in
                    tile(button)
                }
                if editing {
                    Button {
                        let new = PadButton(title: "Nuevo", symbol: "square",
                                            action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))]))
                        store.items.append(new)
                        editingID = new.id
                    } label: {
                        tileLabel(title: "Añadir", symbol: "plus", subtitle: nil, dashed: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("padAdd")
                }
            }
            if !status.isEmpty {
                Text(status)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("padStatus")
            }
        }
        .padding()
        .themedScreen()
        .navigationTitle("Panel")
        .toolbar {
            Button(editing ? "Hecho" : "Editar") { editing.toggle() }
                .accessibilityIdentifier("padEdit")
        }
        .navigationDestination(item: $editingID) { id in
            if let i = store.items.firstIndex(where: { $0.id == id }) {
                PadButtonEditor(button: $store.items[i]) {
                    store.items.remove(at: i)
                    editingID = nil
                }
            }
        }
    }

    private func tile(_ button: PadButton) -> some View {
        Button {
            if editing { editingID = button.id } else { run(button) }
        } label: {
            tileLabel(title: button.title, symbol: button.symbol,
                      subtitle: button.isAppSpecific ? button.app : nil, dashed: false)
        }
        .buttonStyle(.plain)
        .disabled(!editing && link.state != .ready)
        .accessibilityIdentifier("pad.\(button.title)")
    }

    private func tileLabel(title: String, symbol: String, subtitle: String?, dashed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius == 0 ? 0 : 16)
        return VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title)
                .frame(height: 34)
            Text(title)
                .font(theme.fonts.label)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle).font(theme.fonts.caption).foregroundStyle(theme.palette.secondaryText).lineLimit(1)
            }
        }
        .foregroundStyle(theme.palette.text)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 100)
        .background(shape.fill(dashed ? Color.clear : theme.palette.surface))
        .overlay {
            if dashed {
                shape.stroke(theme.palette.secondaryText, style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            } else {
                shape.stroke(theme.palette.border, lineWidth: theme.borderWidth)
            }
        }
        .contentShape(shape)
    }

    private func run(_ button: PadButton) {
        Task {
            do {
                switch button.action {
                case .keys(let steps):
                    for segment in Shortcut.segments(steps) {
                        switch segment {
                        case .text: break
                        case .fixed(let text):
                            if !text.isEmpty { try await link.send(text: text) }
                        case .keys(let keys):
                            try await link.send(command: VozKeyProtocol.keyCombo(target: VozKeyProtocol.broadcastTarget, keys))
                        }
                    }
                case .host(let action):
                    try await link.send(command: VozKeyProtocol.hostAction(target: VozKeyProtocol.broadcastTarget, action))
                }
                status = button.title
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

struct PadButtonEditor: View {
    @Binding var button: PadButton
    let delete: () -> Void

    private static let symbols = [
        "square", "return", "keyboard", "command", "rectangle.on.rectangle", "camera.viewfinder",
        "app", "terminal", "gamecontroller", "headphones", "speaker.wave.2", "speaker.plus",
        "speaker.minus", "speaker.slash", "playpause", "forward", "backward", "mic", "bubble.left",
        "link", "moon", "lock", "bolt", "star",
    ]

    private var isHost: Binding<Bool> {
        Binding {
            if case .host = button.action { true } else { false }
        } set: { host in
            button.action = host
                ? .host(HostAction(kind: .openApp))
                : .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])
        }
    }

    var body: some View {
        Form {
            Section("Botón") {
                TextField("Nombre", text: $button.title)
                    .accessibilityIdentifier("padTitle")
                Picker("Icono", selection: $button.symbol) {
                    ForEach(Self.symbols, id: \.self) { Label($0, systemImage: $0).labelStyle(.iconOnly).tag($0) }
                }
                .pickerStyle(.navigationLink)
            }
            Section {
                Picker("Hace", selection: isHost) {
                    Text("Teclas").tag(false)
                    Text("Acción en el equipo").tag(true)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(isHost.wrappedValue
                     ? "La ejecuta la app de VozKey en el Mac o el plugin de la Deck."
                     : "La placa las pulsa como teclado. Funciona en cualquier destino.")
            }
            switch button.action {
            case .keys:
                StepsSection(title: "Teclas", steps: Binding {
                    if case .keys(let s) = button.action { s } else { [] }
                } set: { button.action = .keys($0) }, allowsDictatedText: false)
            case .host(let action):
                hostSection(action)
            }
            Section {
                TextField("Todas las apps", text: Binding(
                    get: { button.app ?? "" },
                    set: { button.app = $0.isEmpty ? nil : $0 }
                ))
                .autocorrectionDisabled()
                if let app = FocusProfiles.shared.current, !button.isAppSpecific {
                    Button("Usar «\(app)»") { button.app = app }
                }
            } header: {
                Text("Solo con la app en foco")
            } footer: {
                Text("Vacío: el botón sale siempre. Con una app, solo sale cuando está en foco.")
            }
            Section {
                Button("Borrar botón", role: .destructive, action: delete)
            }
        }
        .navigationTitle(button.title.isEmpty ? "Botón" : button.title)
    }

    @ViewBuilder
    private func hostSection(_ action: HostAction) -> some View {
        let binding = Binding<HostAction> {
            if case .host(let a) = button.action { a } else { action }
        } set: { button.action = .host($0) }
        Section("Acción") {
            Picker("Acción", selection: binding.kind) {
                ForEach(HostAction.Kind.allCases, id: \.self) { Label($0.name, systemImage: $0.symbol).tag($0) }
            }
            if let arg = action.kind.argument {
                TextField(arg.example, text: binding.argument)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel(arg.label)
            }
        }
    }
}
