import Foundation

/// The user's vocabulary as a Whisper prompt, and the guard against its side effect: on
/// silence or noise Whisper can answer with the prompt itself instead of what was said.
nonisolated enum VocabularyEcho {
    /// The words as a list Whisper reads as prior context; nil when there are none.
    static func prompt(_ vocabulary: [String]) -> String? {
        let words = vocabulary.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return words.isEmpty ? nil : words.joined(separator: ", ") + "."
    }

    /// True when at least 3 vocabulary entries appear in list order and make up at least 75%
    /// of the words in `text`: the prompt read back, not speech.
    static func isEcho(_ text: String, vocabulary: [String]) -> Bool {
        let said = words(text)
        guard !said.isEmpty else { return false }
        var position = 0, entries = 0, covered = 0
        for entry in vocabulary.map(words) where !entry.isEmpty {
            guard let start = find(entry, in: said, from: position) else { continue }
            position = start + entry.count
            entries += 1
            covered += entry.count
        }
        return entries >= 3 && Double(covered) >= 0.75 * Double(said.count)
    }

    private static func find(_ entry: [String], in said: [String], from position: Int) -> Int? {
        guard said.count - entry.count >= position else { return nil }
        return (position...(said.count - entry.count)).first { Array(said[$0..<$0 + entry.count]) == entry }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
