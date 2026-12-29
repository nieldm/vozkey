import SwiftUI

/// Settings: one row per topic, each with its own screen.
struct SettingsView: View {
    @Bindable var store: ShortcutStore
    @Bindable var abbreviations: AbbreviationStore
    @Bindable var postProcessor: PostProcessor
    let targets: [VozKeyProtocol.Target]
    /// For the Placa simulada switch and «Mac por la red»; nil hides them.
    var link: (any BoardLink)?
    @Bindable var profiles = FocusProfiles.shared
    @Bindable var ptt = PushToTalk.shared
    @Bindable var dictationSettings = DictationSettings.shared
    @Bindable var themeChoice = ThemeChoice.shared
    var plugins = PluginRegistry.shared

    var body: some View {
        List {
            Section {
                NavigationLink {
                    SpeechModelSettingsView()
                } label: {
                    LabeledContent { Text(dictationSettings.model.name) } label: { Label("Modelo de voz", systemImage: "waveform") }
                }
                .accessibilityIdentifier("settingsSpeechModel")
                NavigationLink {
                    VoiceCommandsView(targets: targets)
                } label: {
                    Label("Comandos de voz", systemImage: "text.bubble")
                }
                .accessibilityIdentifier("settingsVoiceCommands")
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
                    VocabularyEditor(words: $postProcessor.vocabulary)
                } label: {
                    LabeledContent {
                        Text("\(postProcessor.vocabulary.filter { !$0.isEmpty }.count)")
                    } label: {
                        Label("Vocabulario", systemImage: "character.book.closed")
                    }
                }
                .accessibilityIdentifier("settingsVocabulary")
                NavigationLink {
                    PolishSettingsView(postProcessor: postProcessor)
                } label: {
                    LabeledContent { Text(postProcessor.enabled ? "Sí" : "No") } label: { Label("Pulir el dictado", systemImage: "wand.and.stars") }
                }
                NavigationLink {
                    AyudanteSettingsView()
                } label: {
                    Label("Ayudante", systemImage: "sparkles")
                }
                .accessibilityIdentifier("settingsAyudante")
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
                if let mac = link?.networkMac {
                    NavigationLink {
                        NetworkMacView(mac: mac)
                    } label: {
                        LabeledContent { Text(mac.paired?.name ?? String(localized: "No")) } label: {
                            Label("Mac por la red", systemImage: "wifi")
                        }
                    }
                    .accessibilityIdentifier("settingsNetworkMac")
                }
            } header: {
                Text("Mac y Deck")
            }
            .themedRow()
            if !plugins.plugins.isEmpty {
                Section {
                    NavigationLink {
                        PluginsView(registry: plugins)
                    } label: {
                        LabeledContent { Text("\(plugins.activePlugins.count)") } label: { Label("Plugins", systemImage: "puzzlepiece.extension") }
                    }
                    .accessibilityIdentifier("settingsPlugins")
                }
                .themedRow()
            }
            Section {
                Picker(selection: $themeChoice.id) {
                    ForEach(Theme.ID.allCases) { Text($0.name).tag($0) }
                } label: {
                    Label("Tema", systemImage: "paintpalette")
                }
                .accessibilityIdentifier("themePicker")
            } header: {
                Text("Apariencia")
            }
            .themedRow()
            Section {
                NavigationLink {
                    StorageView()
                } label: {
                    Label("Almacenamiento", systemImage: "internaldrive")
                }
                .accessibilityIdentifier("settingsStorage")
            }
            .themedRow()
            Section {
                NavigationLink {
                    CommandLogView()
                } label: {
                    LabeledContent { Text("\(CommandLog.shared.entries.count)") } label: {
                        Label("Registro de comandos", systemImage: "list.bullet.rectangle")
                    }
                }
                .accessibilityIdentifier("settingsCommandLog")
            } header: {
                Text("Depuración")
            }
            .themedRow()
            BackupSection()
                .themedRow()
            if let link {
                Section {
                    Toggle(isOn: Binding { link.simulated } set: { link.simulated = $0 }) {
                        Label("Placa simulada", systemImage: "cpu")
                    }
                    .accessibilityIdentifier("simulatedBoardToggle")
                } header: {
                    Text("Pruebas")
                } footer: {
                    Text("Lo que la app enviaría a la placa se anota en el Registro del menú, sin Bluetooth.")
                }
                .themedRow()
            }
        }
        .themedScreen()
        .navigationTitle("Ajustes")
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
                            Text(item.phrases.first.map { $0.isEmpty ? String(localized: "Sin frase") : $0 } ?? String(localized: "Sin frase"))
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
        .navigationTitle(item.phrases.first ?? String(localized: "Abreviatura"))
    }
}

struct VocabularyEditor: View {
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
                Text("""
                    Nombres, jerga o términos técnicos tal como quieres que se escriban. \
                    Whisper los oye mientras transcribe, Parakeet y Whisper corrigen las palabras parecidas, y Pulir el dictado los usa al corregir.
                    """)
            }
        }
        .navigationTitle("Vocabulario")
    }
}

struct PushToTalkView: View {
    @Bindable var ptt = PushToTalk.shared

    var body: some View {
        Form {
            Section {
                Toggle("Push to talk desde el Mac o la Deck", isOn: $ptt.enabled)
            } footer: {
                Text("""
                    Mantén R4 en la Deck, o el atajo de la app del Mac, y habla. \
                    Al soltar, VozKey envía el texto. La app tiene que estar abierta en el iPhone.
                    """)
            }
        }
        .navigationTitle("Push to talk")
    }
}
