import Foundation
import Testing
@testable import VozKey

/// «Respuesta hablada»: heard in Spanish and English, it says and shows the time or the last
/// dictation in the dictation language, at the rate saved in its settings.
struct SpokenReplyTests {
    let storage = InMemoryStorage()
    /// 14:05 and 13:05 today, in the time zone the formatter uses.
    static let afternoon = Calendar.current.date(bySettingHour: 14, minute: 5, second: 0, of: .now)!
    static let one = Calendar.current.date(bySettingHour: 13, minute: 5, second: 0, of: .now)!

    final class Outputs {
        var shown: [String] = []
        var said: [(text: String, rate: Double)] = []
    }

    func registry(_ plugin: SpokenReplyPlugin, locale: String = "es-ES", last: String? = nil,
                  outputs: Outputs = Outputs()) -> PluginRegistry {
        let r = PluginRegistry(plugins: [plugin], store: PluginStore(storage: storage), storage: storage,
                               secrets: { _ in InMemorySecretStore() })
        r.setActive(plugin.id, true)
        r.outputs = PluginOutputs(speak: { text, rate, _ in outputs.said.append((text, rate)) }, show: { outputs.shown.append($0) },
                                  locale: { Locale(identifier: locale) }, lastDictation: { last })
        return r
    }

    @Test func itIsOffUntilTheUserTurnsItOn() {
        let r = PluginRegistry(plugins: PluginRegistry.compiledIn, store: PluginStore(storage: storage), storage: storage,
                               secrets: { _ in InMemorySecretStore() })
        #expect(r.plugins.map(\.id).contains("spoken-reply"))
        #expect(!r.isActive("spoken-reply"))
    }

    @Test func itsPhrasesAreHeardInSpanishAndEnglishWithoutClashing() {
        let r = registry(SpokenReplyPlugin())
        let store = VoiceCommandStore(storage: storage)
        let spanish = CommandLexicon.for(.spanish, store: store, plugins: r)
        let english = CommandLexicon.for(.english, store: store, plugins: r)
        #expect(VoiceCommand.parse("¿Qué hora es?", shortcuts: [], lexicon: spanish)?.command == .plugin("spoken-reply", "time", args: [:]))
        #expect(VoiceCommand.parse("repite", shortcuts: [], lexicon: spanish)?.command == .plugin("spoken-reply", "repeat", args: [:]))
        #expect(VoiceCommand.parse("What time is it?", shortcuts: [], lexicon: english)?.command == .plugin("spoken-reply", "time", args: [:]))
        #expect(VoiceCommand.parse("repeat", shortcuts: [], lexicon: english)?.command == .plugin("spoken-reply", "repeat", args: [:]))
        #expect(spanish.pluginConflicts(shortcuts: []).isEmpty)
        #expect(english.pluginConflicts(shortcuts: []).isEmpty)
    }

    @Test func itSaysAndShowsTheTimeInTheDictationLanguage() async {
        let outputs = Outputs()
        let r = registry(SpokenReplyPlugin { Self.afternoon }, outputs: outputs)
        #expect(await r.perform("spoken-reply", "time", args: [:]) == .done)
        #expect(outputs.shown == ["Son las 14:05"])
        #expect(outputs.said.map(\.text) == ["Son las 14:05"])

        let english = Outputs()
        let en = registry(SpokenReplyPlugin { Self.afternoon }, locale: "en-US", outputs: english)
        _ = await en.perform("spoken-reply", "time", args: [:])
        #expect(english.said.first?.text.hasPrefix("It's 2:05") == true)
    }

    @Test func oneOClockIsSingularInSpanish() {
        #expect(SpokenReplyPlugin.sayTime(Self.one, locale: Locale(identifier: "es-ES")) == "Son las 13:05")
        let early = Calendar.current.date(bySettingHour: 1, minute: 5, second: 0, of: .now)!
        #expect(SpokenReplyPlugin.sayTime(early, locale: Locale(identifier: "es-ES")) == "Es la 1:05")
    }

    @Test func repeatSaysTheLastDictationOrThatThereIsNone() async {
        let outputs = Outputs()
        _ = await registry(SpokenReplyPlugin(), last: "nos vemos mañana", outputs: outputs).perform("spoken-reply", "repeat", args: [:])
        #expect(outputs.said.map(\.text) == ["nos vemos mañana"])

        let none = Outputs()
        _ = await registry(SpokenReplyPlugin(), locale: "en-US", outputs: none).perform("spoken-reply", "repeat", args: [:])
        #expect(none.shown == ["Nothing to repeat"])
    }

    @Test func theRateIsSavedAndUsedForAnswersAndTheVoiceTest() async {
        let outputs = Outputs()
        let plugin = SpokenReplyPlugin()
        let r = registry(plugin, outputs: outputs)
        plugin.rate = 1.3
        let again = SpokenReplyPlugin()
        _ = registry(again)
        #expect(again.rate == 1.3)

        _ = await r.perform("spoken-reply", "repeat", args: [:])
        await plugin.tryVoice()
        #expect(outputs.said.map(\.rate) == [1.3, 1.3])
        #expect(outputs.said.last?.text == "Así sueno.")
    }
}
