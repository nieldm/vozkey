import SwiftUI

/// The user's voice shortcuts: say the phrase at the end of a segment and the board presses the
/// combination. Each shortcut has a global combination and optional per-slot variants.
struct ShortcutsView: View {
    @Bindable var store: ShortcutStore
    let targets: [VozKeyProtocol.Target]

    var body: some View {
        List {
            Section {
                ForEach($store.items) { $shortcut in
                    NavigationLink {
                        ShortcutEditor(shortcut: $shortcut, targets: targets)
                    } label: {
                        HStack {
                            Text(shortcut.phrase.isEmpty ? "Sin frase" : shortcut.phrase)
                            Spacer()
                            Text(shortcut.combo.display).foregroundStyle(.secondary).monospaced()
                            if !shortcut.variants.isEmpty {
                                Image(systemName: "square.stack").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { store.items.remove(atOffsets: $0) }
            } footer: {
                Text("Di la frase al final de lo que dictas, por ejemplo «hola cerrar app». ⌘ es Cmd en el Mac y Super en Linux.")
            }
        }
        .navigationTitle("Atajos")
        .toolbar {
            Button {
                store.items.append(Shortcut(phrase: "", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("A"))))
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Nuevo atajo")
        }
    }
}

private struct ShortcutEditor: View {
    @Binding var shortcut: Shortcut
    let targets: [VozKeyProtocol.Target]

    private var slots: [VozKeyProtocol.Target] { targets.filter { !$0.isUSB && $0.paired } }

    var body: some View {
        Form {
            Section("Frase") {
                TextField("cerrar app", text: $shortcut.phrase)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("Todos los destinos") {
                ComboEditor(combo: $shortcut.combo)
            }
            ForEach(slots, id: \.id) { t in
                Section {
                    Toggle("Variante propia", isOn: variantEnabled(t.id))
                    if let binding = variant(t.id) {
                        ComboEditor(combo: binding)
                    }
                } header: {
                    Text(t.label)
                }
            }
        }
        .navigationTitle(shortcut.phrase.isEmpty ? "Atajo" : shortcut.phrase)
    }

    private func variantEnabled(_ id: UInt8) -> Binding<Bool> {
        Binding {
            shortcut.variants[id] != nil
        } set: { on in
            shortcut.variants[id] = on ? shortcut.combo : nil
        }
    }

    private func variant(_ id: UInt8) -> Binding<KeyCombo>? {
        guard shortcut.variants[id] != nil else { return nil }
        return Binding { shortcut.variants[id] ?? shortcut.combo } set: { shortcut.variants[id] = $0 }
    }
}

private struct ComboEditor: View {
    @Binding var combo: KeyCombo

    var body: some View {
        HStack {
            modifier("⌃", KeyCombo.ctrl)
            modifier("⌥", KeyCombo.alt)
            modifier("⇧", KeyCombo.shift)
            modifier("⌘", KeyCombo.gui)
            Spacer()
            Picker("Tecla", selection: $combo.key) {
                ForEach(HIDKey.all, id: \.code) { Text($0.label).tag($0.code) }
            }
            .labelsHidden()
        }
        Text(combo.display).monospaced().foregroundStyle(.secondary)
    }

    private func modifier(_ label: String, _ bit: UInt8) -> some View {
        let on = combo.modifiers & bit != 0
        return Button(label) { combo.modifiers ^= bit }
            .buttonStyle(.bordered)
            .tint(on ? .accentColor : .secondary)
            .font(.title3)
    }
}
