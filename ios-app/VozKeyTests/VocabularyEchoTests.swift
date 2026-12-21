import Testing
@testable import VozKey

struct VocabularyEchoTests {
    let vocabulary = ["Ragnaros", "SwiftUI", "nieldm", "VozKey"]

    @Test func theListReadBackIsAnEcho() {
        #expect(VocabularyEcho.isEcho("Ragnaros, SwiftUI, nieldm, VozKey.", vocabulary: vocabulary))
    }

    @Test func aPartOfTheListInOrderIsAnEcho() {
        #expect(VocabularyEcho.isEcho("SwiftUI nieldm VozKey", vocabulary: vocabulary))
    }

    @Test func aSentenceThatUsesTheWordsIsNot() {
        #expect(!VocabularyEcho.isEcho("abre VozKey y escribe a nieldm sobre SwiftUI mañana", vocabulary: vocabulary))
    }

    @Test func twoWordsAreNotEnough() {
        #expect(!VocabularyEcho.isEcho("SwiftUI VozKey", vocabulary: vocabulary))
    }

    @Test func wordsOutOfOrderAreNot() {
        #expect(!VocabularyEcho.isEcho("VozKey nieldm SwiftUI", vocabulary: vocabulary))
    }

    @Test func noVocabularyNeverEchoes() {
        #expect(!VocabularyEcho.isEcho("hola", vocabulary: []))
    }

    @Test func thePromptListsTheWords() {
        #expect(VocabularyEcho.prompt(vocabulary) == "Ragnaros, SwiftUI, nieldm, VozKey.")
        #expect(VocabularyEcho.prompt(["", " "]) == nil)
    }
}
