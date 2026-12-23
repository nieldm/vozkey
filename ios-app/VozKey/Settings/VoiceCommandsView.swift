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
                        PhrasesEditor(title: kind.name, detail: kind.detail, grammars: grammars,
                                      phrases: { grammar in
                                          Binding { store[grammar: grammar][kind] ?? [] } set: { store[grammar: grammar][kind] = $0 }
                                      },
                                      defaults: { $0 == .english ? kind.defaultEnglishPhrases : kind.defaultPhrases })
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
                Text("""
                    Casi todos se dicen al final de una frase, antes de una pausa, y se pueden encadenar: \
                    «haz estos cambios intro publicar». «Procesar» y «Preguntar a VozKey» van al principio, y «Deshacer» se dice solo.
                    """)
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
