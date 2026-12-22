import SwiftUI

/// A plugin's «Frases de voz»: each command with its phrases in Spanish and English, edited as in
/// Comandos de voz, and «Restaurar».
struct PluginPhrasesView: View {
    let plugin: any VozKeyPlugin
    let registry: PluginRegistry
    var shortcuts = ShortcutStore.shared

    private var conflicts: [(phrase: CommandLexicon.PluginPhrase, winner: VoiceCommand)] {
        CommandLexicon.current.pluginConflicts(shortcuts: shortcuts.items).filter {
            if case .plugin(let id, _, _) = $0.phrase.command { id == plugin.id } else { false }
        }
    }

    var body: some View {
        List {
            phrasesSection.themedRow()
        }
        .themedScreen()
        .navigationTitle("Frases de voz")
    }

    /// Each command with its phrases in Spanish and English, edited as in Comandos de voz.
    private var phrasesSection: some View {
        Section {
            ForEach(registry.voiceCommands(of: plugin.id), id: \.key) { command in
                NavigationLink {
                    PhrasesEditor(title: command.title, grammars: CommandLexicon.Grammar.allCases,
                                  phrases: { phrases(command.key, $0) },
                                  defaults: { original(command.key)?[grammar: $0] ?? [] },
                                  warnings: { unheard(command) })
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(command.title)
                        Text(summary(command)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .accessibilityIdentifier("pluginCommand-\(command.key)")
            }
            Button("Restaurar", systemImage: "arrow.counterclockwise") { registry.restorePhrases(of: plugin.id) }
                .disabled(!registry.hasEditedPhrases(plugin.id))
                .accessibilityIdentifier("pluginPhrasesRestore")
        } header: {
            Text("Frases")
        } footer: {
            Text("Se oyen las del idioma del dictado; en Automático, las de los dos. «Restaurar» vuelve a las del plugin.")
        }
    }

    private func phrases(_ key: String, _ grammar: CommandLexicon.Grammar) -> Binding<[String]> {
        Binding {
            registry.voiceCommands(of: plugin.id).first { $0.key == key }?[grammar: grammar] ?? []
        } set: { list in
            guard var command = registry.voiceCommands(of: plugin.id).first(where: { $0.key == key }) else { return }
            command[grammar: grammar] = list
            registry.setPhrases(command, of: plugin.id)
        }
    }

    private func original(_ key: String) -> PluginVoiceCommand? {
        (plugin as? any ProvidesVoiceCommands)?.voiceCommands.first { $0.key == key }
    }

    private func summary(_ command: PluginVoiceCommand) -> String {
        let list = (command.spanish + command.english).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return list.isEmpty ? String(localized: "Desactivado: no tiene ninguna frase") : list.map { "«\($0)»" }.joined(separator: ", ")
    }

    private func unheard(_ command: PluginVoiceCommand) -> [String] {
        conflicts.filter { $0.phrase.command == .plugin(plugin.id, command.action, args: command.args) }
            .map { String(localized: "«\($0.phrase.phrase)» no se oirá: gana «\($0.winner.phrase())»") }
    }
}
