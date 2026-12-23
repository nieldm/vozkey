import Testing
@testable import VozKey

struct VocabularyCorrectionTests {
    let vocabulary = ["Ragnaros", "SwiftUI", "nieldm", "VozKey", "mergeamos"]

    func fix(_ text: String) -> String { VocabularyCorrection.correct(text, vocabulary: vocabulary) }

    @Test func aCloseMisspellingTakesTheVocabularySpelling() {
        #expect(fix("ataca a Ragnaroz ya") == "ataca a Ragnaros ya")
        #expect(fix("abre voskey") == "abre VozKey")
    }

    @Test func theSameWordInAnotherCaseTakesTheVocabularyCase() {
        #expect(fix("Nieldm y swiftui") == "nieldm y SwiftUI")
    }

    @Test func wordsSplitApartAreJoined() {
        #expect(fix("usa swift ui para eso") == "usa SwiftUI para eso")
        #expect(fix("escribe a niel dm") == "escribe a nieldm")
    }

    @Test func punctuationAroundTheWordStays() {
        #expect(fix("Hola, Ragnaroz.") == "Hola, Ragnaros.")
        #expect(fix("¿mergeamo?") == "¿mergeamos?")
    }

    @Test func ordinaryWordsAreLeftAlone() {
        let text = "hola esta es una prueba, me dejamos mica y merit para mañana"
        #expect(fix(text) == text)
    }

    @Test func shortWordsNeedAnExactMatch() {
        #expect(VocabularyCorrection.correct("el gol y la col", vocabulary: ["Gol", "XKCD"]) == "el Gol y la col")
    }

    @Test func noVocabularyChangesNothing() {
        #expect(VocabularyCorrection.correct("ragnaroz", vocabulary: []) == "ragnaroz")
    }

    @Test(arguments: ["Porque esto es una prueba. Publicar.", "es una prueba publicar", "Publicar."])
    func aCommandAtTheEndStillParses(_ phrase: String) throws {
        let fixed = VocabularyCorrection.correct(phrase, vocabulary: vocabulary + ["Cafe", "enviado", "Envíos"])
        #expect(fixed == phrase)
        let parsed = try #require(VoiceCommand.parseChain(fixed, shortcuts: [], lexicon: .for(.spanish)))
        #expect(parsed.commands == [.send])
    }
}
