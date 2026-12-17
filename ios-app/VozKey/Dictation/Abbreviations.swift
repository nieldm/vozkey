import Foundation
import Observation

/// Spoken phrases replaced by a text anywhere in the dictation ("mi email" → an address).
/// Several phrases cover the ways the recognizer may write it ("mi correo", "mi e-mail").
struct Abbreviation: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var phrases: [String]
    var text: String

    /// Whole words only; case, accents and the spacing between words are ignored.
    static func expand(_ input: String, _ list: [Abbreviation]) -> String {
        let pairs = list.flatMap { a in a.phrases.map { ($0, a.text) } }
            .filter { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.1.isEmpty }
            .sorted { $0.0.count > $1.0.count }
        var out = input
        for (phrase, text) in pairs {
            guard let regex = try? NSRegularExpression(pattern: pattern(phrase), options: [.caseInsensitive]) else { continue }
            let range = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: range,
                                                 withTemplate: NSRegularExpression.escapedTemplate(for: text))
        }
        return out
    }

    /// Where abbreviations occur in `input`, as character offsets, for highlighting.
    static func spans(_ input: String, _ list: [Abbreviation]) -> [Range<Int>] {
        let phrases = list.flatMap(\.phrases).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var out: [Range<Int>] = []
        for phrase in phrases {
            guard let regex = try? NSRegularExpression(pattern: pattern(phrase), options: [.caseInsensitive]) else { continue }
            for m in regex.matches(in: input, range: NSRange(input.startIndex..., in: input)) {
                guard let r = Range(m.range, in: input) else { continue }
                let start = input.distance(from: input.startIndex, to: r.lowerBound)
                let span = start..<(start + input[r].count)
                if !out.contains(where: { $0.overlaps(span) }) { out.append(span) }
            }
        }
        return out
    }

    private static let accents: [Character: String] = [
        "a": "aáàä", "e": "eéèë", "i": "iíìï", "o": "oóòö", "u": "uúùü", "n": "nñ",
    ]

    private static func pattern(_ phrase: String) -> String {
        let folded = phrase.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
        let words = folded.split(whereSeparator: \.isWhitespace).map { word in
            word.map { c in
                accents[c].map { "[\($0)]" } ?? NSRegularExpression.escapedPattern(for: String(c))
            }.joined()
        }
        return #"(?<![\p{L}\p{N}])"# + words.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#
    }
}

/// Kept on the phone only, as JSON in UserDefaults.
@Observable
final class AbbreviationStore {
    static let shared = AbbreviationStore()
    private static let key = "VozKeyAbbreviations"

    var items: [Abbreviation] {
        didSet {
            if let data = try? JSONEncoder().encode(items) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        }
    }

    init() {
        let data = UserDefaults.standard.data(forKey: Self.key)
        items = data.flatMap { try? JSONDecoder().decode([Abbreviation].self, from: $0) } ?? []
    }
}
