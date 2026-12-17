import SwiftUI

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
        // A kind the editor doesn't offer (an open-apps button) still shows as selected.
        let kinds = HostAction.Kind.editable + (HostAction.Kind.editable.contains(action.kind) ? [] : [action.kind])
        Section("Acción") {
            Picker("Acción", selection: binding.kind) {
                ForEach(kinds, id: \.self) { Label($0.name, systemImage: $0.symbol).tag($0) }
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
