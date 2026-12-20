import SwiftUI

/// Every spoken command: the built-in ones with editable phrases, "cambiar a", and the user's shortcuts.
struct VoiceCommandsView: View {
    @Bindable var store = VoiceCommandStore.shared
    var shortcuts = ShortcutStore.shared
    var settings = DictationSettings.shared
    let targets: [VozKeyProtocol.Target]

    /// The lists that apply to the dictation language: Spanish, English or both in Automático.
    private var grammars: [CommandLexicon.Grammar] { CommandLexicon.grammars(for: settings.language) }

    var body: some View {
        List {
            Section {
                ForEach(BuiltinCommand.allCases) { kind in
                    NavigationLink {
                        PhrasesEditor(kind: kind, store: store, grammars: grammars)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(kind.name, systemImage: kind.symbol)
                            Text(summary(for: kind)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .accessibilityIdentifier("command-\(kind.rawValue)")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Label("Cambiar de destino", systemImage: "arrow.left.arrow.right")
                    ForEach(grammars, id: \.self) { grammar in
                        Text(switchHint(grammar)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Se dicen al final de una frase, antes de una pausa, y se pueden encadenar: «haz estos cambios intro enviar».")
            }
            Section {
                NavigationLink {
                    ShortcutsListView(store: shortcuts, targets: targets)
                } label: {
                    LabeledContent { Text("\(shortcuts.items.count)") } label: { Label("Tus atajos", systemImage: "command") }
                }
            } footer: {
                Text("Un atajo con la misma frase que un comando tiene prioridad.")
            }
            Section {
                Button("Restaurar frases originales", systemImage: "arrow.counterclockwise", role: .destructive) { store.reset() }
            }
        }
        .navigationTitle("Comandos de voz")
    }

    private func summary(for kind: BuiltinCommand) -> String {
        let list = (store.phrases(for: settings.language)[kind] ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return list.isEmpty ? String(localized: "Desactivado: no tiene ninguna frase")
            : list.map { "«\($0)»" }.joined(separator: ", ")
    }

    private func switchHint(_ grammar: CommandLexicon.Grammar) -> String {
        switch grammar {
        case .spanish: String(localized: "«cambiar a» y el destino: un nombre, «hueco 2», «todos» o «usb»")
        case .english: String(localized: "«switch to» y el destino: un nombre, «slot 2», «all» o «usb»")
        }
    }
}

/// The phrases of one command, a list per grammar of the dictation language.
private struct PhrasesEditor: View {
    let kind: BuiltinCommand
    @Bindable var store: VoiceCommandStore
    let grammars: [CommandLexicon.Grammar]

    var body: some View {
        Form {
            ForEach(grammars, id: \.self) { grammar in
                list(grammar)
            }
            if grammars.contains(where: { phrases(for: $0).wrappedValue != defaults(for: $0) }) {
                Section {
                    Button("Volver a las originales", systemImage: "arrow.counterclockwise") {
                        for grammar in grammars { phrases(for: grammar).wrappedValue = defaults(for: grammar) }
                    }
                }
            }
        }
        .navigationTitle(kind.name)
    }

    private func list(_ grammar: CommandLexicon.Grammar) -> some View {
        let phrases = phrases(for: grammar)
        return Section {
            ForEach(phrases.wrappedValue.indices, id: \.self) { i in
                TextField("frase", text: phrases[i])
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .onDelete { phrases.wrappedValue.remove(atOffsets: $0) }
            Button("Añadir frase", systemImage: "plus") { phrases.wrappedValue.append("") }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                if grammar == grammars.first { Text(kind.detail) }
                if grammars.count > 1 { Text(grammar == .english ? "Inglés" : "Español").bold() }
            }
        } footer: {
            if grammar == grammars.last {
                Text("Da igual las mayúsculas, los acentos y la puntuación. Añade variantes por si el dictado lo escribe distinto.")
            }
        }
    }

    private func phrases(for grammar: CommandLexicon.Grammar) -> Binding<[String]> {
        Binding { store[grammar: grammar][kind] ?? [] } set: { store[grammar: grammar][kind] = $0 }
    }

    private func defaults(for grammar: CommandLexicon.Grammar) -> [String] {
        grammar == .english ? kind.defaultEnglishPhrases : kind.defaultPhrases
    }
}
