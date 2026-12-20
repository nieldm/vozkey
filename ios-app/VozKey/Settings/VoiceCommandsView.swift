import SwiftUI

/// Every spoken command: the built-in ones with editable phrases, "cambiar a", and the user's shortcuts.
struct VoiceCommandsView: View {
    @Bindable var store = VoiceCommandStore.shared
    var shortcuts = ShortcutStore.shared
    let targets: [VozKeyProtocol.Target]

    var body: some View {
        List {
            Section {
                ForEach(BuiltinCommand.allCases) { kind in
                    NavigationLink {
                        PhrasesEditor(kind: kind, phrases: binding(for: kind))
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
                    Text("«cambiar a» y el destino: un nombre, «hueco 2», «todos» o «usb»")
                        .font(.caption).foregroundStyle(.secondary)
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
        let list = (store.phrases(for: .auto)[kind] ?? []).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return list.isEmpty ? "Desactivado: no tiene ninguna frase" : list.map { "«\($0)»" }.joined(separator: ", ")
    }

    private func binding(for kind: BuiltinCommand) -> Binding<[String]> {
        Binding { store.phrases[kind] ?? [] } set: { store.phrases[kind] = $0 }
    }
}

private struct PhrasesEditor: View {
    let kind: BuiltinCommand
    @Binding var phrases: [String]

    var body: some View {
        Form {
            Section {
                ForEach(phrases.indices, id: \.self) { i in
                    TextField("frase", text: $phrases[i])
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .onDelete { phrases.remove(atOffsets: $0) }
                Button("Añadir frase", systemImage: "plus") { phrases.append("") }
            } header: {
                Text(kind.detail)
            } footer: {
                Text("Da igual las mayúsculas, los acentos y la puntuación. Añade variantes por si el dictado lo escribe distinto.")
            }
            if phrases != kind.defaultPhrases {
                Section {
                    Button("Volver a las originales", systemImage: "arrow.counterclockwise") { phrases = kind.defaultPhrases }
                }
            }
        }
        .navigationTitle(kind.name)
    }
}
