import SwiftUI

struct ShortcutEditor: View {
    @Binding var shortcut: Shortcut
    let targets: [VozKeyProtocol.Target]

    private var slots: [VozKeyProtocol.Target] { targets.filter(\.paired) }

    var body: some View {
        Form {
            Section {
                Text(shortcut.summary)
                    .font(.title.monospaced().weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("shortcutSummary")
            }
            Section("Frase") {
                TextField("cerrar app", text: $shortcut.phrase)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                TextField("Todas las apps", text: Binding(
                    get: { shortcut.app ?? "" },
                    set: { shortcut.app = $0.isEmpty ? nil : $0 }
                ))
                .autocorrectionDisabled()
                if let app = FocusProfiles.shared.current, !shortcut.isAppSpecific {
                    Button("Usar «\(app)»") { shortcut.app = app }
                }
            } header: {
                Text("Solo en la app")
            } footer: {
                Text("Vacío: en cualquier app. Con una app, el atajo solo funciona cuando está en foco y gana a uno general con la misma frase.")
            }
            Section {
                Picker("Hace", selection: Binding { shortcut.mando != nil } set: { shortcut.mando = $0 ? .a : nil }) {
                    Text("Pasos").tag(false)
                    Text("Mando").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("shortcutKind")
            } footer: {
                if shortcut.mando != nil {
                    Text("Pulsa y suelta un botón del Mando en el ordenador elegido. No funciona con todos a la vez.")
                }
            }
            if let mando = shortcut.mando {
                Section("Botón de mando") {
                    Picker("Botón", selection: Binding { mando } set: { shortcut.mando = $0 }) {
                        ForEach(MandoButton.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            } else {
                PasosSection(title: String(localized: "Todos los destinos"), steps: $shortcut.steps)
                ForEach(slots, id: \.id) { t in
                    Section {
                        Toggle("Variante propia para \(t.label)", isOn: variantEnabled(t.id))
                    }
                    if let binding = variant(t.id) {
                        PasosSection(title: t.label, steps: binding)
                    }
                }
            }
        }
        .navigationTitle(shortcut.phrase.isEmpty ? String(localized: "Atajo") : shortcut.phrase)
    }

    private func variantEnabled(_ id: UInt8) -> Binding<Bool> {
        Binding {
            shortcut.variants[id] != nil
        } set: { on in
            shortcut.variants[id] = on ? shortcut.steps : nil
        }
    }

    private func variant(_ id: UInt8) -> Binding<[Paso]>? {
        guard shortcut.variants[id] != nil else { return nil }
        return Binding { shortcut.variants[id] ?? shortcut.steps } set: { shortcut.variants[id] = $0 }
    }
}

/// Key combinations pressed in order. A combination with no modifiers is a single key.
struct StepsSection: View {
    let title: String
    @Binding var steps: [KeyCombo]
    /// A pad button can type fixed text between its keys; a Paso of keys has its own text Paso for that.
    var allowsText = false

    var body: some View {
        Section {
            ForEach(steps.indices, id: \.self) { i in
                if steps[i].isFixedText {
                    TextField("/w nombre ", text: Binding(
                        get: { steps[i].text ?? "" },
                        set: { steps[i].text = $0 }
                    ))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .monospaced()
                } else {
                    ComboEditor(combo: $steps[i])
                }
            }
            .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { offsets in
                if steps.count > offsets.count { steps.remove(atOffsets: offsets) }
            }
            if steps.count < VozKeyProtocol.maxSteps {
                if allowsText {
                    Menu {
                        Button("Tecla", systemImage: "keyboard") { steps.append(KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))) }
                        Button("Texto fijo", systemImage: "character.textbox") { steps.append(.fixed("")) }
                    } label: {
                        Label("Añadir paso", systemImage: "plus")
                    }
                } else {
                    Button("Añadir tecla", systemImage: "plus") { steps.append(KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))) }
                }
            }
        } header: {
            Text(title)
        }
    }
}

private struct ComboEditor: View {
    @Binding var combo: KeyCombo

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                modifier("⌃", "Ctrl", KeyCombo.ctrl)
                modifier("⌥", "Alt", KeyCombo.alt)
                modifier("⇧", String(localized: "Mayús"), KeyCombo.shift)
                modifier("⌘", "Cmd", KeyCombo.gui)
            }
            Picker("Tecla", selection: $combo.key) {
                ForEach(HIDKey.Group.allCases, id: \.self) { group in
                    Section(group.name) {
                        ForEach(HIDKey.all.filter { $0.group == group }, id: \.code) { Text($0.title).tag($0.code) }
                    }
                }
            }
            .pickerStyle(.menu)
        }
        .padding(.vertical, 4)
    }

    private func modifier(_ symbol: String, _ name: String, _ bit: UInt8) -> some View {
        let on = combo.modifiers & bit != 0
        return Button { combo.modifiers ^= bit } label: {
            VStack(spacing: 2) {
                Text(symbol).font(.title3)
                Text(name).font(.caption2)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(on ? .accentColor : .secondary)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
