import Testing
@testable import VozKey

struct CorrectionTests {
    @Test func misheardWordsJoinOneEntry() {
        let abbreviations = AbbreviationStore()
        abbreviations.items = []
        let post = PostProcessor()
        post.vocabulary = []
        Correction.save(heard: "Ride", as: "raid", abbreviations: abbreviations, postProcessor: post)
        Correction.save(heard: "rey", as: "raid", abbreviations: abbreviations, postProcessor: post)
        Correction.save(heard: "ride", as: "raid", abbreviations: abbreviations, postProcessor: post)
        #expect(abbreviations.items.count == 1)
        #expect(abbreviations.items[0].phrases == ["ride", "rey"])
        #expect(post.vocabulary == ["raid"])
        #expect(Abbreviation.expand("En el Ride de hoy", abbreviations.items) == "En el raid de hoy")
    }
}
