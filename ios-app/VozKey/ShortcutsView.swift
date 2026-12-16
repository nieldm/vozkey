import SwiftUI

/// The user's voice shortcuts: say the phrase at the end of a segment and the board presses the
/// combination. Each shortcut has a global combination and optional per-slot variants.
struct ShortcutsView: View {
    @Bindable var store: ShortcutStore
    @Bindable var abbreviations: AbbreviationStore
    @Bindable var postProcessor: PostProcessor
    let targets: [VozKeyProtocol.Target]
    @Bindable var profiles = FocusProfiles.shared

    var body: some View {
        List {
            Section {
                Toggle("Modo chat según la app", isOn: $profiles.autoChat)
                if profiles.autoChat {
                    ForEach($profiles.chatApps.indices, id: \.self) { i in
                        TextField("World of Warcraft", text: $profiles.chatApps[i])
                            .autocorrectionDisabled()
                    }
                    .onDelete { profiles.chatApps.remove(atOffsets: $0) }
                    Button("Añadir app", systemImage: "plus") { profiles.chatApps.append("") }
                }
                if let app = profiles.current {
                    LabeledContent("En foco ahora", value: app)
                }
            } header: {
                Text("App en foco")
            } footer: {
                Text("Con la app de VozKey en el Mac o el plugin en la Deck, el destino activa el modo chat cuando una de estas apps está delante y lo quita con las demás. Basta con una parte del nombre.")
            }
            Section {
                Toggle("Pulir el dictado", isOn: $postProcessor.enabled)
                    .disabled(postProcessor.unavailableReason != nil && !postProcessor.enabled)
                if let reason = postProcessor.unavailableReason {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if postProcessor.enabled {
                    NavigationLink {
                        VocabularyEditor(words: $postProcessor.vocabulary)
                    } label: {
                        LabeledContent("Vocabulario", value: "\(postProcessor.vocabulary.filter { !$0.isEmpty }.count)")
                    }
                    if let d = postProcessor.lastDuration {
                        LabeledContent("Último pulido", value: d.formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))
                    }
                }
            } header: {
                Text("Posprocesado")
            } footer: {
                Text("Antes de enviar, el modelo de Apple en el iPhone quita repeticiones y muletillas, arregla la puntuación y usa tu vocabulario. Sin conexión. Los comandos y las abreviaturas no pasan por el modelo.")
            }
            Section {
                ForEach($abbreviations.items) { $item in
                    NavigationLink {
                        AbbreviationEditor(item: $item)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.phrases.first.map { $0.isEmpty ? "Sin frase" : $0 } ?? "Sin frase")
                            Text(item.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .onDelete { abbreviations.items.remove(atOffsets: $0) }
                Button("Nueva abreviatura", systemImage: "plus") {
                    abbreviations.items.append(Abbreviation(phrases: [""], text: ""))
                }
            } header: {
                Text("Abreviaturas")
            } footer: {
                Text("Se sustituyen en cualquier parte de lo que dictas, por ejemplo «mi email».")
            }
            Section {
                ForEach($store.items) { $shortcut in
                    NavigationLink {
                        ShortcutEditor(shortcut: $shortcut, targets: targets)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(shortcut.phrase.isEmpty ? "Sin frase" : shortcut.phrase)
                                if shortcut.isAppSpecific, let app = shortcut.app {
                                    Text("Solo en \(app)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(Shortcut.display(shortcut.steps)).foregroundStyle(.secondary).monospaced().lineLimit(1)
                            if !shortcut.variants.isEmpty {
                                Image(systemName: "square.stack").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { store.items.remove(atOffsets: $0) }
            } header: {
                Text("Atajos")
            } footer: {
                Text("Di la frase al final de lo que dictas, por ejemplo «hola cerrar app». Un atajo puede tener varios pasos, como ⌘A → Del, un «Texto fijo» que se escribe tal cual y un «Texto dictado» para colocar lo que dijiste: Enter → «/w Ana » → texto → Enter. ⌘ es Cmd en el Mac y Super en Linux.")
            }
        }
        .navigationTitle("Atajos y abreviaturas")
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
            StepsSection(title: "Todos los destinos", steps: $shortcut.steps)
            ForEach(slots, id: \.id) { t in
                Section {
                    Toggle("Variante propia para \(t.label)", isOn: variantEnabled(t.id))
                }
                if let binding = variant(t.id) {
                    StepsSection(title: t.label, steps: binding)
                }
            }
        }
        .navigationTitle(shortcut.phrase.isEmpty ? "Atajo" : shortcut.phrase)
    }

    private func variantEnabled(_ id: UInt8) -> Binding<Bool> {
        Binding {
            shortcut.variants[id] != nil
        } set: { on in
            shortcut.variants[id] = on ? shortcut.steps : nil
        }
    }

    private func variant(_ id: UInt8) -> Binding<[KeyCombo]>? {
        guard shortcut.variants[id] != nil else { return nil }
        return Binding { shortcut.variants[id] ?? shortcut.steps } set: { shortcut.variants[id] = $0 }
    }
}

/// The steps of one sequence, pressed in order. A step with no modifiers is a single key.
private struct StepsSection: View {
    let title: String
    @Binding var steps: [KeyCombo]

    var body: some View {
        Section {
            ForEach(steps.indices, id: \.self) { i in
                if steps[i].isDictatedText {
                    Label("Texto dictado", systemImage: "text.bubble").foregroundStyle(.tint)
                } else if steps[i].isFixedText {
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
            if steps.count < Shortcut.maxSteps {
                Menu {
                    Button("Tecla", systemImage: "keyboard") {
                        steps.append(KeyCombo(modifiers: 0, key: HIDKey.code("Enter")))
                    }
                    Button("Texto fijo", systemImage: "character.textbox") {
                        steps.append(.fixed(""))
                    }
                    Button("Texto dictado", systemImage: "text.bubble") {
                        steps.append(.dictatedText)
                    }
                    .disabled(steps.contains(where: \.isDictatedText))
                } label: {
                    Label("Añadir paso", systemImage: "plus")
                }
            }
        } header: {
            Text(title)
        } footer: {
            Text(Shortcut.display(steps)).monospaced()
        }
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
                ForEach(HIDKey.groups, id: \.self) { group in
                    Section(group) {
                        ForEach(HIDKey.all.filter { $0.group == group }, id: \.code) { Text($0.label).tag($0.code) }
                    }
                }
            }
            .labelsHidden()
        }
    }

    private func modifier(_ label: String, _ bit: UInt8) -> some View {
        let on = combo.modifiers & bit != 0
        return Button(label) { combo.modifiers ^= bit }
            .buttonStyle(.bordered)
            .tint(on ? .accentColor : .secondary)
            .font(.title3)
    }
}

private struct AbbreviationEditor: View {
    @Binding var item: Abbreviation

    var body: some View {
        Form {
            Section {
                ForEach(item.phrases.indices, id: \.self) { i in
                    TextField("mi email", text: $item.phrases[i])
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .onDelete { offsets in
                    if item.phrases.count > offsets.count { item.phrases.remove(atOffsets: offsets) }
                }
                Button("Otra forma de decirlo", systemImage: "plus") { item.phrases.append("") }
            } header: {
                Text("Lo que dices")
            } footer: {
                Text("Añade variantes por si el dictado lo escribe distinto: «mi correo», «mi e-mail».")
            }
            Section("Lo que se escribe") {
                TextEditor(text: $item.text)
                    .frame(minHeight: 80)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .navigationTitle(item.phrases.first ?? "Abreviatura")
    }
}

private struct VocabularyEditor: View {
    @Binding var words: [String]

    var body: some View {
        Form {
            Section {
                ForEach(words.indices, id: \.self) { i in
                    TextField("Ragnaros", text: $words[i])
                        .autocorrectionDisabled()
                }
                .onDelete { words.remove(atOffsets: $0) }
                Button("Añadir palabra", systemImage: "plus") { words.append("") }
            } footer: {
                Text("Nombres, jerga o términos técnicos tal como quieres que se escriban.")
            }
        }
        .navigationTitle("Vocabulario")
    }
}
