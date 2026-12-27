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

    var plugins = PluginRegistry.shared
    var shortcuts = ShortcutStore.shared

    private enum Kind { case keys, media, host, mando, plugin, shortcut }

    /// Every pad action that the plugins offer, with the plugin that runs it.
    private var pluginActions: [(plugin: any VozKeyPlugin, action: PluginPadAction)] {
        plugins.plugins.flatMap { plugin in ((plugin as? any ProvidesPadActions)?.padActions ?? []).map { (plugin, $0) } }
    }

    private var kind: Binding<Kind> {
        Binding {
            switch button.action {
            case .keys: .keys
            case .media: .media
            case .host: .host
            case .mando: .mando
            case .plugin: .plugin
            case .shortcut: .shortcut
            }
        } set: { kind in
            switch kind {
            case .keys: button.action = .keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])
            case .media: button.action = .media(.eject)
            case .host: button.action = .host(HostAction(kind: .openApp))
            case .mando: button.action = .mando(.a)
            case .plugin:
                guard let first = pluginActions.first else { return }
                button.action = .plugin(first.plugin.id, first.action.action, args: first.action.args)
            case .shortcut:
                guard let first = shortcuts.items.first else { return }
                button.action = .shortcut(first.id)
            }
        }
    }

    private var kindFooter: String {
        switch kind.wrappedValue {
        case .keys: String(localized: "La placa las pulsa como teclado. Funciona en cualquier destino.")
        case .media:
            String(localized: "Teclas multimedia que pulsa la placa, sin la app del Mac. En el iPhone, Expulsar muestra u oculta el teclado en pantalla.")
        case .host: String(localized: "La ejecuta la app de VozKey en el Mac o el plugin de la Deck.")
        case .mando: String(localized: "Mantiene pulsado un botón del Mando mientras lo tocas. Solo con un ordenador elegido, no con todos.")
        case .plugin: String(localized: "La ejecuta un plugin. Con el plugin desactivado, el botón se queda atenuado y no hace nada.")
        case .shortcut: String(localized: "Ejecuta los Pasos del atajo en orden. Si uno falla, se para y lo anota en el Historial.")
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
                    Text("Multimedia").tag(Kind.media)
                    Text("Acción en el equipo").tag(Kind.host)
                    Text("Mando").tag(Kind.mando)
                    if !pluginActions.isEmpty || button.plugin != nil { Text("Plugin").tag(Kind.plugin) }
                    if !shortcuts.items.isEmpty { Text("Atajo").tag(Kind.shortcut) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("padKind")
            } footer: {
                Text(kindFooter)
            }
            switch button.action {
            case .keys:
                StepsSection(title: String(localized: "Teclas"), steps: Binding {
                    if case .keys(let s) = button.action { s } else { [] }
                } set: { button.action = .keys($0) }, allowsText: true)
            case .media(let key):
                Section("Tecla multimedia") {
                    Picker("Tecla", selection: Binding { key } set: { button.action = .media($0) }) {
                        ForEach(MediaKey.allCases, id: \.self) { Label($0.name, systemImage: $0.symbol).tag($0) }
                    }
                    .accessibilityIdentifier("padMediaKey")
                }
            case .host(let action):
                hostSection(action)
            case .mando(let mando):
                Section("Botón de mando") {
                    Picker("Botón", selection: Binding { mando } set: { button.action = .mando($0) }) {
                        ForEach(MandoButton.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            case .plugin:
                Section("Plugin") {
                    Picker("Acción", selection: Binding { button.action } set: { button.action = $0 }) {
                        ForEach(Array(pluginActions.enumerated()), id: \.offset) { _, item in
                            Label("\(item.plugin.name): \(item.action.title)", systemImage: item.action.symbol)
                                .tag(PadAction.plugin(item.plugin.id, item.action.action, args: item.action.args))
                        }
                    }
                }
            case .shortcut(let id):
                Section("Atajo") {
                    Picker("Atajo", selection: Binding { id } set: { button.action = .shortcut($0) }) {
                        if !shortcuts.items.contains(where: { $0.id == id }) { Text("Atajo borrado").tag(id) }
                        ForEach(shortcuts.items) { Text($0.phrase.isEmpty ? String(localized: "Sin frase") : $0.phrase).tag($0.id) }
                    }
                    .accessibilityIdentifier("padShortcut")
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
                Text("App del botón")
            } footer: {
                Text("Vacío: actúa sobre la app en foco. Con una app, el botón cambia a ella antes de pulsar; si no está abierta, no hace nada.")
            }
            Section {
                Button("Borrar botón", role: .destructive, action: delete)
            }
        }
        .navigationTitle(button.title.isEmpty ? String(localized: "Botón") : button.title)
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
