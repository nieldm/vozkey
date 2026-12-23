import Foundation
import Testing
@testable import VozKey

/// Plugin phrases per language, below built-in commands, shortcuts and «cambiar a», and only while the plugin is on.
struct PluginRecognitionTests {
    let storage = InMemoryStorage()
    let plugin = EchoPlugin()
    let hello = VoiceCommand.plugin("eco", "eco", args: ["text": "hola"])

    func registry(_ plugins: [EchoPlugin]? = nil, active: Bool = true) -> PluginRegistry {
        let list = plugins ?? [plugin]
        let r = PluginRegistry(plugins: list, store: PluginStore(storage: storage), storage: storage,
                               secrets: { _ in InMemorySecretStore() })
        for p in list { r.setActive(p.id, active) }
        return r
    }

    func lexicon(_ language: SpeechLanguage, _ plugins: PluginRegistry) -> CommandLexicon {
        .for(language, store: VoiceCommandStore(storage: storage), plugins: plugins)
    }

    @Test func aPluginPhraseIsHeardInItsLanguageAndChainsWithBuiltIns() {
        let plugins = registry()
        let spanish = lexicon(.spanish, plugins)
        #expect(VoiceCommand.parse("vale di hola", shortcuts: [], lexicon: spanish)?.command == hello)
        #expect(VoiceCommand.parse("okay say hello", shortcuts: [], lexicon: spanish) == nil)
        #expect(VoiceCommand.parse("okay say hello", shortcuts: [], lexicon: lexicon(.english, plugins))?.command == hello)
        #expect(VoiceCommand.parseChain("vale di hola publicar", shortcuts: [], lexicon: spanish)?.commands == [hello, .send])
    }

    @Test func anInactivePluginIsNotHeard() {
        #expect(VoiceCommand.parse("vale di hola", shortcuts: [], lexicon: lexicon(.spanish, registry(active: false))) == nil)
    }

    @Test func builtInsShortcutsAndCambiarAWinOverAPlugin() {
        plugin.voiceCommands = [
            PluginVoiceCommand(action: "a", title: "a", spanish: ["publicar"], english: []),
            PluginVoiceCommand(action: "b", title: "b", spanish: ["cerrar app"], english: []),
            PluginVoiceCommand(action: "c", title: "c", spanish: ["cambiar a spotify"], english: []),
            PluginVoiceCommand(action: "d", title: "d", spanish: ["di hola"], english: []),
        ]
        let other = EchoPlugin(id: "otro")
        other.voiceCommands = [PluginVoiceCommand(action: "e", title: "e", spanish: ["di hola"], english: [])]
        let spanish = lexicon(.spanish, registry([plugin, other]))
        let close = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Q")))
        #expect(VoiceCommand.parse("texto publicar", shortcuts: [close], lexicon: spanish)?.command == .send)
        #expect(VoiceCommand.parse("texto cerrar app", shortcuts: [close], lexicon: spanish)?.command == .shortcut(close))
        #expect(VoiceCommand.parse("cambiar a spotify", shortcuts: [close], lexicon: spanish)?.command == .switchTo("spotify"))

        let conflicts = spanish.pluginConflicts(shortcuts: [close])
        #expect(conflicts.map(\.phrase.phrase) == ["publicar", "cerrar app", "cambiar a spotify", "di hola"])
        #expect(conflicts.map(\.winner) == [.send, .shortcut(close), .switchTo("spotify"), .plugin("eco", "d", args: [:])])
    }

    @Test func editedPhrasesAreHeardKeptAndRestored() {
        let plugins = registry()
        var command = plugins.voiceCommands(of: "eco")[0]
        command[grammar: .spanish] = ["saluda", " "]
        plugins.setPhrases(command, of: "eco")
        let spanish = lexicon(.spanish, plugins)
        #expect(VoiceCommand.parse("vale saluda", shortcuts: [], lexicon: spanish)?.command == hello)
        #expect(VoiceCommand.parse("vale di hola", shortcuts: [], lexicon: spanish) == nil)
        #expect(spanish.plugins.map(\.phrase) == ["saluda"])
        #expect(VoiceCommand.parse("okay say hello", shortcuts: [], lexicon: lexicon(.english, plugins))?.command == hello)
        #expect(hello.phrase(in: spanish, plugins: plugins) == "saluda")
        #expect(registry().voiceCommands(of: "eco")[0].spanish == ["saluda", " "])
        #expect(plugin.voiceCommands[0].spanish == ["di hola"])

        plugins.restorePhrases(of: "eco")
        #expect(!plugins.hasEditedPhrases("eco"))
        #expect(VoiceCommand.parse("vale di hola", shortcuts: [], lexicon: lexicon(.spanish, plugins))?.command == hello)
        #expect(registry().voiceCommands(of: "eco") == plugin.voiceCommands)
    }

    @Test func phrasesBackToTheDefaultsAreNoEdit() {
        let plugins = registry()
        var command = plugins.voiceCommands(of: "eco")[0]
        command.english = ["hello"]
        plugins.setPhrases(command, of: "eco")
        #expect(plugins.hasEditedPhrases("eco"))
        command.english = ["say hello"]
        plugins.setPhrases(command, of: "eco")
        #expect(!plugins.hasEditedPhrases("eco"))
    }

    @Test func olvidarCuentaForgetsTheEditedPhrases() throws {
        let plugins = registry()
        var command = plugins.voiceCommands(of: "eco")[0]
        command.spanish = ["saluda"]
        plugins.setPhrases(command, of: "eco")
        try plugins.forget("eco")
        #expect(!plugins.hasEditedPhrases("eco"))
        #expect(plugins.voiceCommands(of: "eco") == plugin.voiceCommands)
        #expect(registry().voiceCommands(of: "eco") == plugin.voiceCommands)
    }

    @Test func anEditedPhraseThatClashesIsAConflict() {
        let plugins = registry()
        #expect(lexicon(.spanish, plugins).pluginConflicts(shortcuts: []).isEmpty)
        var command = plugins.voiceCommands(of: "eco")[0]
        command.spanish = ["publicar"]
        plugins.setPhrases(command, of: "eco")
        let conflicts = lexicon(.spanish, plugins).pluginConflicts(shortcuts: [])
        #expect(conflicts.map(\.phrase.phrase) == ["publicar"])
        #expect(conflicts.map(\.winner) == [.send])
    }

    @Test func aDeactivatedPluginsPadButtonIsOff() {
        let button = PadButton(title: "Hola", symbol: "hand.wave", action: .plugin("eco", "eco", args: [:]))
        #expect(button.pluginIsOff(registry(active: false)))
        #expect(!button.pluginIsOff(registry()))
        #expect(PadButton(title: "Enter", symbol: "return", action: .keys([])).pluginIsOff(registry(active: false)) == false)
    }
}
