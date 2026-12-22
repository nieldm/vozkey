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

/// One plugin: its switch, the phrases of it that will not be heard, its settings, the row to its phrases and «Olvidar cuenta».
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

    private var commandCount: String {
        let count = registry.voiceCommands(of: plugin.id).count
        return count == 1 ? String(localized: "1 comando") : String(localized: "\(count) comandos")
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
            if registry.isActive(plugin.id), let settings = plugin as? any ProvidesSettings {
                settings.settingsView().themedRow()
            }
            if !registry.voiceCommands(of: plugin.id).isEmpty {
                Section {
                    NavigationLink {
                        PluginPhrasesView(plugin: plugin, registry: registry, shortcuts: shortcuts)
                    } label: {
                        LabeledContent("Frases de voz", value: commandCount)
                    }
                    .accessibilityIdentifier("pluginPhrases")
                }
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

}
