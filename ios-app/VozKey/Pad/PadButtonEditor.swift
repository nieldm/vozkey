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

    private enum Kind { case keys, host, mando }

    private var kind: Binding<Kind> {
        Binding {
            switch button.action {
            case .keys: .keys
            case .host: .host
            case .mando: .mando
            }
        } set: { kind in
            switch kind {
            case .keys: button.action = .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])
            case .host: button.action = .host(HostAction(kind: .openApp))
            case .mando: button.action = .mando(.a)
            }
        }
    }

    private var kindFooter: String {
        switch kind.wrappedValue {
        case .keys: String(localized: "La placa las pulsa como teclado. Funciona en cualquier destino.")
        case .host: String(localized: "La ejecuta la app de VozKey en el Mac o el plugin de la Deck.")
        case .mando: String(localized: "Mantiene pulsado un botón del Mando mientras lo tocas. Solo con un ordenador elegido, no con todos.")
        }
    }

    var body: some View {
        Form {
            Section {
                TextField("Nombre", text: $button.title)
                    .accessibilityIdentifier("padTitle")
                HStack {
                    TextField("Icono", text: $button.symbol)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("padSymbol")
                    PadIcon(button.symbol)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                }
                Picker("Iconos sugeridos", selection: $button.symbol) {
                    ForEach(Self.symbols, id: \.self) { Label($0, systemImage: $0).labelStyle(.iconOnly).tag($0) }
                }
                .pickerStyle(.navigationLink)
            } header: {
                Text("Botón")
            } footer: {
                Text("El icono puede ser el nombre de un símbolo de SF Symbols, un emoji o un texto corto.")
            }
            Section {
                Picker("Hace", selection: kind) {
                    Text("Teclas").tag(Kind.keys)
                    Text("Acción en el equipo").tag(Kind.host)
                    Text("Mando").tag(Kind.mando)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("padKind")
            } footer: {
                Text(kindFooter)
            }
            switch button.action {
            case .keys:
                StepsSection(title: "Teclas", steps: Binding {
                    if case .keys(let s) = button.action { s } else { [] }
                } set: { button.action = .keys($0) }, allowsDictatedText: false)
            case .host(let action):
                hostSection(action)
            case .mando(let mando):
                Section("Botón de mando") {
                    Picker("Botón", selection: Binding { mando } set: { button.action = .mando($0) }) {
                        ForEach(MandoButton.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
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
