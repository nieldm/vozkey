import Foundation
import Testing
@testable import VozKey

struct VoiceCommandStoreTests {
    func freshStore() -> (VoiceCommandStore, InMemoryStorage) {
        let storage = InMemoryStorage()
        return (VoiceCommandStore(storage: storage), storage)
    }

    @Test func anEditedPhraseTriggersItsCommandAndSurvivesRelaunch() {
        let (store, storage) = freshStore()
        store.phrases[.send] = ["mándalo"]
        let phrases = VoiceCommandStore(storage: storage).phrases
        #expect(VoiceCommand.parse("hola mándalo", shortcuts: [], lexicon: CommandLexicon(phrases: phrases, grammars: [.spanish]))?.command == .send)
        #expect(VoiceCommand.parse("hola publicar", shortcuts: [], lexicon: CommandLexicon(phrases: phrases, grammars: [.spanish])) == nil)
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

struct RenamedCommandTests {
    /// «enviar» became «publicar» and «VozKey borrar» «VozKey descartar»: saved lists follow, the user's own phrases stay.
    @Test func savedOldWordsBecomeTheNewOnes() {
        #expect(VoiceCommandStore.renamed(["enviar", "envía", "manda"], .send) == ["publicar", "publica", "manda"])
        #expect(VoiceCommandStore.renamed(["vozkey borrar", "boski borrar", "quita eso"], .clear)
                == ["vozkey descartar", "boski descartar", "quita eso"])
        #expect(VoiceCommandStore.renamed(["publicar", "enviar"], .send) == ["publicar"])
        #expect(VoiceCommandStore.renamed(["intro"], .enter) == ["intro"])
    }
}
