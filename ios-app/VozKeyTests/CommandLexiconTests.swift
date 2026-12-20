import Foundation
import Testing
@testable import VozKey

/// Spoken commands in each dictation language: phrases and the grammar of «cambiar a» / «switch to».
struct CommandLexiconTests {
    private func store() -> VoiceCommandStore {
        VoiceCommandStore(defaults: UserDefaults(suiteName: "CommandLexiconTests.\(UUID())")!)
    }

    private func target(_ id: UInt8, _ name: String) throws -> VozKeyProtocol.Target {
        var b = [UInt8](repeating: 0, count: 28)
        b[0] = id; b[1] = 1
        b.replaceSubrange(11..<(11 + name.utf8.count), with: Array(name.utf8))
        return try VozKeyProtocol.Target(Data(b))
    }

    @Test func englishPhrasesInEnglishAndAuto() {
        let store = store()
        let english = CommandLexicon.for(.english, store: store)
        let auto = CommandLexicon.for(.auto, store: store)
        let spanish = CommandLexicon.for(.spanish, store: store)
        #expect(VoiceCommand.parse("see you send", shortcuts: [], lexicon: english)?.command == .send)
        #expect(VoiceCommand.parse("that's it, stop listening.", shortcuts: [], lexicon: english)?.command == .stop)
        #expect(VoiceCommand.parse("hola enviar", shortcuts: [], lexicon: english) == nil)
        #expect(VoiceCommand.parse("hola enviar", shortcuts: [], lexicon: auto)?.command == .send)
        #expect(VoiceCommand.parse("see you send", shortcuts: [], lexicon: auto)?.command == .send)
        #expect(VoiceCommand.parse("see you send", shortcuts: [], lexicon: spanish) == nil)
    }

    @Test func englishPhrasesCanBeTurnedOff() {
        let store = store()
        store.englishPhrases[.clear] = ["scratch that"]
        let auto = CommandLexicon.for(.auto, store: store)
        #expect(VoiceCommand.parse("pulsa clear", shortcuts: [], lexicon: auto) == nil)
        #expect(VoiceCommand.parse("pulsa cancel", shortcuts: [], lexicon: auto) == nil)
        #expect(VoiceCommand.parse("oops scratch that", shortcuts: [], lexicon: auto)?.command == .clear)
        #expect(VoiceCommand.parse("me equivoqué borrar", shortcuts: [], lexicon: auto)?.command == .clear)
    }

    @Test func englishPhrasesAreSaved() {
        let defaults = UserDefaults(suiteName: "CommandLexiconTests.\(UUID())")!
        VoiceCommandStore(defaults: defaults).englishPhrases[.send] = ["ship it"]
        let reloaded = VoiceCommandStore(defaults: defaults)
        #expect(reloaded.englishPhrases[.send] == ["ship it"])
        #expect(reloaded.phrases[.send] == BuiltinCommand.send.defaultPhrases)
        reloaded.reset()
        #expect(reloaded.englishPhrases[.send] == BuiltinCommand.send.defaultEnglishPhrases)
    }

    @Test func switchToFollowsTheLanguage() {
        let store = store()
        let english = CommandLexicon.for(.english, store: store)
        let r = VoiceCommand.parse("bye, switch to the Deck.", shortcuts: [], lexicon: english)
        #expect(r?.command == .switchTo("the Deck"))
        #expect(r?.before == "bye")
        #expect(VoiceCommand.parse("hola cambiar a Mac", shortcuts: [], lexicon: english) == nil)
        #expect(VoiceCommand.parse("bye switch to Mac", shortcuts: [], lexicon: .for(.spanish, store: store)) == nil)
        let auto = CommandLexicon.for(.auto, store: store)
        #expect(VoiceCommand.parse("hola cambiar a Mac", shortcuts: [], lexicon: auto)?.command == .switchTo("Mac"))
        #expect(VoiceCommand.parse("bye switch to Mac", shortcuts: [], lexicon: auto)?.command == .switchTo("Mac"))
    }

    @Test func resolveInEnglish() throws {
        let list = [try target(0, "Mac"), try target(1, "Steam Deck")]
        let english = CommandLexicon(phrases: [:], grammars: [.english])
        let spanish = CommandLexicon(phrases: [:], grammars: [.spanish])
        #expect(VoiceCommand.resolve("slot two", in: list, lexicon: english) == 1)
        #expect(VoiceCommand.resolve("Slot 3", in: list, lexicon: english) == 2)
        #expect(VoiceCommand.resolve("the Deck", in: list, lexicon: english) == 1)
        #expect(VoiceCommand.resolve("everyone", in: list, lexicon: english) == VozKeyProtocol.broadcastTarget)
        #expect(VoiceCommand.resolve("hueco dos", in: list, lexicon: english) == nil)
        #expect(VoiceCommand.resolve("slot two", in: list, lexicon: spanish) == nil)
        #expect(VoiceCommand.resolve("la Deck", in: list, lexicon: spanish) == 1)
        #expect(VoiceCommand.resolve("hueco cinco", in: list, lexicon: spanish) == nil)
        let auto = CommandLexicon(phrases: [:], grammars: [.spanish, .english])
        #expect(VoiceCommand.resolve("slot two", in: list, lexicon: auto) == 1)
        #expect(VoiceCommand.resolve("hueco dos", in: list, lexicon: auto) == 1)
    }
}
