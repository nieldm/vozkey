import Foundation
import Testing
@testable import VozKey

/// Kitten TTS in Spanish: the Swift G2P gives what kittenml gives through espeak-ng, checked against the fixture
/// that scripts/kitten/words.py writes.
struct KittenSpanishTests {
    private final class Token {}

    private static func fixture(_ name: String) throws -> URL {
        try #require(Bundle(for: Token.self).url(forResource: name, withExtension: "json"))
    }

    /// `cases`: [kind, text, phonemes].
    private struct Words: Decodable {
        let cases: [[String]]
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
}
