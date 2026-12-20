import Foundation
import Testing
@testable import VozKey

struct VoiceCommandStoreTests {
    func freshStore() -> (VoiceCommandStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: "VoiceCommandStoreTests-\(UUID())")!
        return (VoiceCommandStore(defaults: defaults), defaults)
    }

    @Test func anEditedPhraseTriggersItsCommandAndSurvivesRelaunch() {
        let (store, defaults) = freshStore()
        store.phrases[.send] = ["mándalo"]
        let phrases = VoiceCommandStore(defaults: defaults).phrases
        #expect(VoiceCommand.parse("hola mándalo", shortcuts: [], lexicon: CommandLexicon(phrases: phrases, grammars: [.spanish]))?.command == .send)
        #expect(VoiceCommand.parse("hola enviar", shortcuts: [], lexicon: CommandLexicon(phrases: phrases, grammars: [.spanish])) == nil)
    }

    @Test func multiWordPhrasesWork() {
        let (store, _) = freshStore()
        store.phrases[.clear] = ["olvida eso"]
        let m = VoiceCommand.parse("esto no vale, olvida eso.", shortcuts: [], lexicon: CommandLexicon(phrases: store.phrases, grammars: [.spanish]))
        #expect(m?.command == .clear)
        #expect(m?.before == "esto no vale")
    }

    @Test func aCommandWithNoPhrasesIsOff() {
        let (store, _) = freshStore()
        store.phrases[.stop] = []
        #expect(VoiceCommand.parse("ya está parar", shortcuts: [], lexicon: CommandLexicon(phrases: store.phrases, grammars: [.spanish])) == nil)
        #expect(VoiceCommand.parse("ya está dejar de escuchar", shortcuts: [], lexicon: CommandLexicon(phrases: store.phrases, grammars: [.spanish])) == nil)
    }

    @Test func resetBringsBackTheDefaults() {
        let (store, _) = freshStore()
        store.phrases[.send] = []
        store.reset()
        #expect(store.phrases[.send] == BuiltinCommand.send.defaultPhrases)
    }
}
