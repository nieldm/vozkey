import Foundation
import Testing
@testable import VozKey

/// Kitten TTS in Spanish: the Swift G2P and tokenizer give what kittenml gives through espeak-ng, checked against
/// the fixtures that scripts/kitten/reference.py and words.py write.
struct KittenSpanishTests {
    private final class Token {}

    private static func fixture(_ name: String) throws -> URL {
        try #require(Bundle(for: Token.self).url(forResource: name, withExtension: "json"))
    }

    private struct Reference: Decodable {
        struct Case: Decodable {
            let text: String
            let chunks: [Chunk]
        }

        struct Chunk: Decodable {
            let phonemes: String
            let input_ids: [Int64]
            let style_row: Int
        }

        let cases: [Case]
    }

    /// `cases`: [kind, text, phonemes].
    private struct Words: Decodable {
        let cases: [[String]]
    }

    @Test func everyReferenceSentenceGivesKittenmlsChunksExactly() throws {
        let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: Self.fixture("KittenSpanishReference")))
        let tokenizer = try KittenTokenizer(vocabURL: Self.fixture("KittenVocab"))
        var mismatches: [String] = []
        for item in reference.cases {
            let expected = item.chunks.map { KittenChunk(phonemes: $0.phonemes, inputIDs: $0.input_ids, styleRow: $0.style_row) }
            let got = tokenizer.chunks(item.text)
            if got != expected {
                mismatches.append("\(item.text)\n  expected \(expected.map(\.phonemes))\n  got      \(got.map(\.phonemes))")
            }
        }
        #expect(reference.cases.count == 43)
        #expect(mismatches.isEmpty, "\(mismatches.count) sentences differ:\n\(mismatches.joined(separator: "\n"))")
    }

    @Test func atLeast98PercentOfTheWordsFixtureMatchesEspeak() throws {
        let words = try JSONDecoder().decode(Words.self, from: Data(contentsOf: Self.fixture("KittenSpanishWords")))
        let mismatches = words.cases.compactMap { entry -> String? in
            let got = SpanishG2P.phonemes(entry[1])
            return got == entry[2] ? nil : "[\(entry[0])] \(entry[1])\n  expected \(entry[2])\n  got      \(got)"
        }
        let rate = 1 - Double(mismatches.count) / Double(words.cases.count)
        print("KittenSpanishWords: \(words.cases.count - mismatches.count)/\(words.cases.count) match")
        mismatches.forEach { print($0) }
        #expect(words.cases.count > 2000)
        #expect(rate >= 0.98, "\(mismatches.count) of \(words.cases.count) differ:\n\(mismatches.joined(separator: "\n"))")
    }

    @Test func aTextWithNoWordsGivesNoChunks() throws {
        let tokenizer = try KittenTokenizer(vocabURL: Self.fixture("KittenVocab"))
        #expect(tokenizer.chunks("").isEmpty)
        #expect(tokenizer.chunks("  ¿¡ ").isEmpty)
    }
}
