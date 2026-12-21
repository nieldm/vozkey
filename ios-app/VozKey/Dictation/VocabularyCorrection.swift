import Foundation

/// Rewrites words that sound like a vocabulary entry with its spelling, for models that take no
/// prompt (Parakeet) and as a second chance for those that do. No language model: words that
/// are the entry split apart («swift ui»), the entry in another case, or a near miss of a long
/// entry with the same first letter («Ragnaroz»). Short entries need an exact match, so
/// ordinary words are not caught.
nonisolated enum VocabularyCorrection {
    /// Entries shorter than this are only matched exactly.
    static let fuzzyLength = 5

    static func correct(_ text: String, vocabulary: [String]) -> String {
        let entries = vocabulary.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !key($0).isEmpty }
            .map { (spelling: $0, key: key($0)) }
        guard !entries.isEmpty else { return text }
        let tokens = text.split(separator: " ", omittingEmptySubsequences: false).map { Token(String($0)) }
        var out: [String] = []
        var i = 0
        while i < tokens.count {
            if let (spelling, span) = match(tokens, at: i, entries) {
                out.append(tokens[i].lead + spelling + tokens[i + span - 1].trail)
                i += span
            } else {
                out.append(tokens[i].text)
                i += 1
            }
        }
        return out.joined(separator: " ")
    }

    /// The longest run of words from `start` that names an entry: several words only when
    /// joined they are the entry exactly, one word also when it is a near miss.
    private static func match(_ tokens: [Token], at start: Int, _ entries: [(spelling: String, key: String)]) -> (String, Int)? {
        for span in stride(from: min(3, tokens.count - start), through: 1, by: -1) {
            let run = tokens[start..<start + span]
            // Punctuation inside the run means separate words.
            if span > 1, run.dropLast().contains(where: { !$0.trail.isEmpty }) || run.dropFirst().contains(where: { !$0.lead.isEmpty }) { continue }
            let joined = run.map(\.key).joined()
            guard !joined.isEmpty else { continue }
            if let exact = entries.first(where: { $0.key == joined }) { return (exact.spelling, span) }
            guard span == 1, joined.count >= fuzzyLength else { continue }
            let near = entries
                .filter { $0.key.count >= fuzzyLength && $0.key.first == joined.first }
                .map { (entry: $0, distance: distance($0.key, joined)) }
                .filter { $0.distance <= max($0.entry.key.count, joined.count) / 5 }
                .min { $0.distance < $1.distance }
            if let near { return (near.entry.spelling, 1) }
        }
        return nil
    }

    private struct Token {
        let text: String, lead: String, core: String, trail: String
        var key: String { VocabularyCorrection.key(core) }

        init(_ text: String) {
            self.text = text
            let isWord: (Character) -> Bool = { $0.isLetter || $0.isNumber }
            let start = text.firstIndex(where: isWord) ?? text.endIndex
            let end = text.lastIndex(where: isWord).map { text.index(after: $0) } ?? start
            lead = String(text[..<start])
            core = String(text[start..<end])
            trail = String(text[end...])
        }
    }

    private static func key(_ s: String) -> String {
        String(s.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var previous = row[0]
            row[0] = i
            for j in stride(from: 1, through: b.count, by: 1) {
                let current = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = current
            }
        }
        return row[b.count]
    }
}
