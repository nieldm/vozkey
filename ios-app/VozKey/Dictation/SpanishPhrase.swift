import Foundation

/// How a spoken word follows the one before it.
nonisolated enum SpanishJoint: Sendable {
    case space
    /// No space: the words of «Wi-Fi», «coma» and the zeros after it.
    case glued
    /// A space with a pause: b d ɡ start hard again, as at the start of a phrase.
    case pause
}

/// The text espeak-ng reads in one go (the chunks of one phrase, split only by quotes or brackets) → the phonemes of
/// each chunk: words read one by one, function words unstressed, then the sounds that depend on their neighbours.
nonisolated enum SpanishPhrase {
    private struct Word {
        var phones: String
        var spelling = ""
        var joint = SpanishJoint.space
        var chunk: Int
        var isNumber = false
        /// Written in capitals, 2 or 3 letters: spelled out inside a longer phrase (la API de…).
        var initials: String?
    }

    static func phonemes(_ chunks: [String]) -> [String] {
        var words = chunks.enumerated().flatMap { words(in: $1, chunk: $0) }
        if words.count >= 3 {
            for index in words.indices {
                guard let initials = words[index].initials else { continue }
                words[index].phones = initials
                words[index].spelling = ""
            }
        }
        unstressFunctionWords(&words)
        for index in words.indices.dropLast() where words[index + 1].joint != .pause {
            words[index].phones = SpanishWord.assimilatingFinalN(words[index].phones, spelling: words[index].spelling,
                                                                 before: words[index + 1].spelling)
        }
        var chars: [Character] = []
        var ranges = Array(repeating: 0..<0, count: chunks.count)
        for (index, word) in words.enumerated() {
            if index > 0 {
                switch word.joint {
                case _ where words[index - 1].chunk != word.chunk: chars.append(" ")
                case .space: chars.append(" ")
                case .glued: break
                case .pause: chars.append(pause)
                }
            }
            let start = chars.count
            chars += word.phones
            let range = ranges[word.chunk]
            ranges[word.chunk] = range.isEmpty ? start..<chars.count : range.lowerBound..<chars.count
        }
        SpanishSounds.realize(&chars)
        return ranges.map { String(chars[$0]).replacingOccurrences(of: String(pause), with: " ") }
    }

    /// Marks a pause inside the phrase until the end.
    static let pause: Character = "‖"

    /// Function words lose their stress inside a phrase, not at its end.
    private static func unstressFunctionWords(_ words: inout [Word]) {
        for index in words.indices.dropLast() where !words[index].isNumber {
            if SpanishLexicon.unstressed.contains(words[index].spelling) {
                words[index].phones = SpanishLexicon.unstress(words[index].phones)
            } else if SpanishLexicon.secondary.contains(words[index].spelling) {
                words[index].phones = SpanishLexicon.demoted(words[index].phones)
            }
        }
    }

    /// The spoken words of a chunk: letter runs (split where a capital follows a small letter), numerals, symbols.
    private static func words(in text: String, chunk: Int) -> [Word] {
        var out: [Word] = []
        var joint = SpanishJoint.space
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            if char.isLetter {
                var end = text.index(after: index)
                while end < text.endIndex, text[end].isLetter { end = text.index(after: end) }
                if SpanishLexicon.words[text[index..<end].lowercased()] == nil { end = camelCaseEnd(text, index, end) }
                let spelling = text[index..<end].lowercased()
                let initials = (2...3).contains(spelling.count) && text[index..<end].allSatisfy(\.isUppercase)
                out.append(Word(phones: SpanishWord.phonemes(spelling), spelling: spelling, joint: joint, chunk: chunk,
                                initials: initials ? SpanishLexicon.spelled(Array(spelling)) : nil))
                index = end
            } else if char.isNumber {
                let end = numeralEnd(text, from: index)
                for (offset, piece) in SpanishNumbers.read(String(text[index..<end])).enumerated() {
                    out.append(Word(phones: piece.phones, joint: offset == 0 ? joint : piece.joint, chunk: chunk, isNumber: true))
                }
                index = end
            } else if let name = SpanishLexicon.symbols[char] {
                out.append(Word(phones: name, joint: joint, chunk: chunk))
                index = text.index(after: index)
            } else {
                joint = char == "-" && !out.isEmpty ? .glued : .space
                index = text.index(after: index)
                continue
            }
            joint = .space
        }
        return out
    }

    /// Where a capital follows a small letter: Voz|Key.
    private static func camelCaseEnd(_ text: String, _ start: String.Index, _ end: String.Index) -> String.Index {
        var cursor = text.index(after: start)
        while cursor < end, !(text[cursor].isUppercase && text[text.index(before: cursor)].isLowercase) {
            cursor = text.index(after: cursor)
        }
        return cursor
    }

    /// Digits, with a comma or point between digits.
    private static func numeralEnd(_ text: String, from start: String.Index) -> String.Index {
        var end = start
        while end < text.endIndex {
            if text[end].isNumber {
                end = text.index(after: end)
            } else if text[end] == "," || text[end] == ".", text.index(after: end) < text.endIndex,
                      text[text.index(after: end)].isNumber {
                end = text.index(after: end)
            } else {
                break
            }
        }
        return end
    }
}

/// The sounds that depend on their neighbours, across words: b d ɡ soft (β ð ɣ) except after a pause or a nasal,
/// and ʝ as ʤ after n.
nonisolated enum SpanishSounds {
    private static let marks: Set<Character> = ["ˈ", "ˌ"]
    private static let nasals: Set<Character> = ["m", "n", "ŋ", "ɲ"]
    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "ɛ", "A", "I", "W", "O", "ə"]
    /// Before these a b d ɡ ending a syllable stays hard: submarino, obtener, Ignacio.
    private static let hardBefore: Set<Character> = ["m", "n", "ŋ", "ɲ", "t", "d", "b", "k", "p", "ɡ"]
    private static let soft: [Character: Character] = ["b": "β", "d": "ð", "ɡ": "ɣ"]

    static func realize(_ chars: inout [Character]) {
        for index in chars.indices {
            let previous = previousPhone(chars, before: index).map { chars[$0] }
            if chars[index] == "ʝ", previous == "n" { chars[index] = "ʤ" }
            guard let softened = soft[chars[index]], let previous, !nasals.contains(previous) else { continue }
            if !staysHard(chars, at: index) { chars[index] = softened }
        }
    }

    /// Ending its word's last syllable (unless a vowel starts the next word), before a nasal or a stop
    /// (d before b softens: adverso), and d before w (dueño).
    private static func staysHard(_ chars: [Character], at index: Int) -> Bool {
        let rest = chars[(index + 1)...].prefix { $0 != " " && $0 != SpanishPhrase.pause }.filter { !marks.contains($0) }
        guard let next = rest.first else {
            return nextPhone(chars, after: index).map { !vowels.contains(chars[$0]) } ?? true
        }
        guard rest.contains(where: vowels.contains) else { return true }
        return chars[index] == "d" && next == "w" || hardBefore.contains(next) && !(chars[index] == "d" && next == "b")
    }

    private static func previousPhone(_ chars: [Character], before index: Int) -> Int? {
        var cursor = index - 1
        while cursor >= 0 {
            if chars[cursor] == SpanishPhrase.pause { return nil }
            if !marks.contains(chars[cursor]), chars[cursor] != " " { return cursor }
            cursor -= 1
        }
        return nil
    }

    private static func nextPhone(_ chars: [Character], after index: Int) -> Int? {
        var cursor = index + 1
        while cursor < chars.count {
            if chars[cursor] == SpanishPhrase.pause { return nil }
            if !marks.contains(chars[cursor]), chars[cursor] != " " { return cursor }
            cursor += 1
        }
        return nil
    }
}
