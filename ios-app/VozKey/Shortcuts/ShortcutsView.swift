import SwiftUI

/// Settings: one row per topic, each with its own screen.
struct SettingsView: View {
    @Bindable var store: ShortcutStore
    @Bindable var abbreviations: AbbreviationStore
    @Bindable var postProcessor: PostProcessor
    let targets: [VozKeyProtocol.Target]
    @Bindable var profiles = FocusProfiles.shared
    @Bindable var ptt = PushToTalk.shared
    @AppStorage("theme") private var themeID = Theme.ID.system

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ShortcutsListView(store: store, targets: targets)
                } label: {
                    LabeledContent { Text("\(store.items.count)") } label: { Label("Atajos", systemImage: "command") }
                }
                .accessibilityIdentifier("settingsShortcuts")
                NavigationLink {
                    AbbreviationsListView(abbreviations: abbreviations)
                } label: {
                    LabeledContent { Text("\(abbreviations.items.count)") } label: { Label("Abreviaturas", systemImage: "text.badge.plus") }
                }
                NavigationLink {
                    PolishSettingsView(postProcessor: postProcessor)
                } label: {
                    LabeledContent { Text(postProcessor.enabled ? "Sí" : "No") } label: { Label("Pulir el dictado", systemImage: "wand.and.stars") }
                }
            } header: {
                Text("Dictado")
            }
            .themedRow()
            Section {
                NavigationLink {
                    FocusSettingsView()
                } label: {
                    LabeledContent { Text(profiles.autoChat ? "Sí" : "No") } label: { Label("Modo chat según la app", systemImage: "bubble.left") }
                }
                .accessibilityIdentifier("settingsFocus")
                NavigationLink {
                    PushToTalkView()
                } label: {
                    LabeledContent { Text(ptt.enabled ? "Sí" : "No") } label: { Label("Push to talk", systemImage: "hand.tap") }
                }
            } header: {
                Text("Mac y Deck")
            }
            .themedRow()
            Section {
                Picker(selection: $themeID) {
                    ForEach(Theme.ID.allCases) { Text($0.name).tag($0) }
                } label: {
                    Label("Tema", systemImage: "paintpalette")
                }
                .accessibilityIdentifier("themePicker")
            } header: {
                Text("Apariencia")
            }
            .themedRow()
        }
        .themedScreen()
        .navigationTitle("Ajustes")
    }
}

struct ShortcutsListView: View {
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

struct AbbreviationsListView: View {
    @Bindable var abbreviations: AbbreviationStore

    var body: some View {
        List {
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
            } footer: {
                Text("Se sustituyen en cualquier parte de lo que dictas, por ejemplo «mi email».")
            }
        }
        .navigationTitle("Abreviaturas")
    }
}

struct PolishSettingsView: View {
    @Bindable var postProcessor: PostProcessor

    var body: some View {
        Form {
            Section {
                Toggle("Pulir el dictado", isOn: $postProcessor.enabled)
                    .disabled(postProcessor.unavailableReason != nil && !postProcessor.enabled)
                if let reason = postProcessor.unavailableReason {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } footer: {
                Text("El modelo de Apple quita repeticiones y muletillas y arregla la puntuación, en el iPhone y sin conexión.")
            }
            if postProcessor.enabled {
                Section {
                    NavigationLink {
                        VocabularyEditor(words: $postProcessor.vocabulary)
                    } label: {
                        LabeledContent("Vocabulario", value: "\(postProcessor.vocabulary.filter { !$0.isEmpty }.count)")
                    }
                    if let d = postProcessor.lastDuration {
                        LabeledContent("Último pulido", value: d.formatted(.units(allowed: [.seconds, .milliseconds], width: .abbreviated)))
                    }
                }
            }
        }
        .navigationTitle("Pulir el dictado")
    }
}

struct FocusSettingsView: View {
    @Bindable var profiles = FocusProfiles.shared

    var body: some View {
        Form {
            Section {
                Toggle("Modo chat según la app", isOn: $profiles.autoChat)
            } footer: {
                Text("El destino pasa a modo chat con estas apps delante y lo quita con las demás. Necesita la app del Mac o el plugin de la Deck.")
            }
            if profiles.autoChat {
                Section("Apps de chat") {
                    ForEach($profiles.chatApps.indices, id: \.self) { i in
                        TextField("World of Warcraft", text: $profiles.chatApps[i])
                            .autocorrectionDisabled()
                    }
                    .onDelete { profiles.chatApps.remove(atOffsets: $0) }
                    Button("Añadir app", systemImage: "plus") { profiles.chatApps.append("") }
                }
            }
            if let app = profiles.current {
                Section {
                    LabeledContent("En foco ahora", value: app)
                }
            }
        }
        .navigationTitle("Modo chat según la app")
    }
}

private struct ShortcutEditor: View {
    @Binding var shortcut: Shortcut
    let targets: [VozKeyProtocol.Target]

    private var slots: [VozKeyProtocol.Target] { targets.filter { !$0.isUSB && $0.paired } }

    var body: some View {
        Form {
            Section {
                Text(Shortcut.display(shortcut.steps))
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
struct StepsSection: View {
    let title: String
    @Binding var steps: [KeyCombo]
    /// Pad buttons have no dictated text to type.
    var allowsDictatedText = true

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
                    if allowsDictatedText {
                        Button("Texto dictado", systemImage: "text.bubble") {
                            steps.append(.dictatedText)
                        }
                        .disabled(steps.contains(where: \.isDictatedText))
                    }
                } label: {
                    Label("Añadir paso", systemImage: "plus")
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
                modifier("⇧", "Mayús", KeyCombo.shift)
                modifier("⌘", "Cmd", KeyCombo.gui)
            }
            Picker("Tecla", selection: $combo.key) {
                ForEach(HIDKey.groups, id: \.self) { group in
                    Section(group) {
                        ForEach(HIDKey.all.filter { $0.group == group }, id: \.code) { Text($0.label).tag($0.code) }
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
