import SwiftUI

/// Ajustes > Plugins: every plugin compiled into the app, on or off.
struct PluginsView: View {
    var registry = PluginRegistry.shared

    var body: some View {
        List {
            Section {
                ForEach(registry.plugins, id: \.id) { plugin in
                    NavigationLink {
                        PluginDetailView(plugin: plugin, registry: registry)
                    } label: {
                        LabeledContent { Text(registry.isActive(plugin.id) ? "Sí" : "No") } label: {
                            Label(plugin.name, systemImage: "puzzlepiece.extension")
                        }
                    }
                    .accessibilityIdentifier("plugin-\(plugin.id.rawValue)")
                }
            } footer: {
                Text("Desactivado, un plugin deja de oír sus frases y sus botones del pad se atenúan. Sus datos se quedan hasta «Olvidar cuenta».")
            }
        }
        .themedScreen()
        .navigationTitle("Plugins")
    }
}

/// One plugin: its switch, the phrases of it that will not be heard, its phrases, its settings and «Olvidar cuenta».
private struct PluginDetailView: View {
    let plugin: any VozKeyPlugin
    let registry: PluginRegistry
    var shortcuts = ShortcutStore.shared
    @State private var confirmingForget = false
    @State private var forgetError: String?

    private var conflicts: [(phrase: CommandLexicon.PluginPhrase, winner: VoiceCommand)] {
        CommandLexicon.current.pluginConflicts(shortcuts: shortcuts.items).filter {
            if case .plugin(let id, _, _) = $0.phrase.command { id == plugin.id } else { false }
        }
    }

    var body: some View {
        List {
            Section {
                Toggle("Activado", isOn: Binding { registry.isActive(plugin.id) } set: { registry.setActive(plugin.id, $0) })
                    .accessibilityIdentifier("pluginToggle")
            }
            .themedRow()
            if !conflicts.isEmpty {
                Section("Frases que no se oirán") {
                    ForEach(Array(conflicts.enumerated()), id: \.offset) { _, conflict in
                        Label("«\(conflict.phrase.phrase)» no se oirá: gana «\(conflict.winner.phrase())»", systemImage: "exclamationmark.triangle")
                    }
                }
                .themedRow()
            }
            if !registry.voiceCommands(of: plugin.id).isEmpty {
                phrasesSection.themedRow()
            }
            if registry.isActive(plugin.id), let settings = plugin as? any ProvidesSettings {
                Section("Ajustes") { settings.settingsView() }
                    .themedRow()
            }
            Section {
                Button("Olvidar cuenta", systemImage: "person.crop.circle.badge.xmark", role: .destructive) { confirmingForget = true }
                    .accessibilityIdentifier("pluginForget")
            } footer: {
                Text(forgetError ?? String(localized: "Borra sus ajustes y sus claves de este iPhone."))
            }
            .themedRow()
        }
        .themedScreen()
        .navigationTitle(plugin.name)
        .confirmationDialog("¿Olvidar la cuenta de \(plugin.name)?", isPresented: $confirmingForget, titleVisibility: .visible) {
            Button("Olvidar cuenta", role: .destructive) {
                do {
                    try registry.forget(plugin.id)
                    forgetError = nil
                } catch {
                    forgetError = error.localizedDescription
                }
            }
            .accessibilityIdentifier("pluginForgetConfirm")
        }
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
