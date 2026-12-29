import Foundation

/// Spanish text → the phoneme string Kitten TTS 2 nano was trained on: what kittenml gives through espeak-ng `es`
/// (same symbols, stress marks, spaces and punctuation), with espeak's diphthongs merged into kittenml's letters.
/// Clean room: built from Spanish phonology and espeak-ng's output alone, never from its GPL source or data files.
///
/// Like kittenml's phonemizer, it cuts the text at punctuation and reads each piece alone; quotes and brackets do
/// not cut a phrase. The punctuation stays in the output, without ¿ ¡ and with «» as “”.
nonisolated enum SpanishG2P {
    private static let marks: Set<Character> = [";", ":", ",", ".", "!", "?", "¡", "¿", "—", "…", "\"", "«", "»", "“",
                                                "”", "(", ")", "{", "}", "[", "]"]
    /// Marks that do not end a phrase: the words on both sides are read together.
    private static let inline: Set<Character> = ["\"", "«", "»", "“", "”", "‘", "’", "„", "‹", "›", "(", ")", "[", "]",
                                                 "{", "}"]
    private static let dropped: Set<Character> = ["¿", "¡", "{", "}", "[", "]"]

    private enum Part {
        case text(String)
        case mark(String)
    }

    static func phonemes(_ text: String) -> String {
        let parts = split(text.replacingOccurrences(of: "«", with: "“").replacingOccurrences(of: "»", with: "”"))
        var spoken = Array(repeating: "", count: parts.count)
        for group in phrases(parts) {
            let chunks = group.compactMap { index -> String? in
                if case let .text(chunk) = parts[index] { chunk } else { nil }
            }
            for (index, phonemes) in zip(group, SpanishPhrase.phonemes(chunks)) { spoken[index] = phonemes }
        }
        var out = ""
        for (index, part) in parts.enumerated() {
            switch part {
            case .text: out += spoken[index]
            case let .mark(mark):
                if out.hasSuffix(" ") { out.removeLast() }
                out += mark.filter { !dropped.contains($0) && ($0 == " " || !$0.isWhitespace) }
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// The text cut into chunks and mark spans (marks with the spaces around them). A comma or point between two
    /// digits is part of a number, not a mark.
    private static func split(_ text: String) -> [Part] {
        let chars = Array(text)
        var parts: [Part] = []
        var chunkStart = 0
        var index = 0
        while index < chars.count {
            guard isMark(chars, index) || chars[index].isWhitespace && markFollows(chars, index) else {
                index += 1
                continue
            }
            var end = index
            while end < chars.count {
                if isMark(chars, end) {
                    end += 1
                    continue
                }
                guard chars[end].isWhitespace else { break }
                while end < chars.count, chars[end].isWhitespace { end += 1 }
                if end == chars.count || !isMark(chars, end) { break }
            }
            if chunkStart < index { parts.append(.text(String(chars[chunkStart..<index]))) }
            parts.append(.mark(String(chars[index..<end])))
            chunkStart = end
            index = end
        }
        if chunkStart < chars.count { parts.append(.text(String(chars[chunkStart...]))) }
        return parts
    }

    private static func isMark(_ chars: [Character], _ index: Int) -> Bool {
        let char = chars[index]
        guard marks.contains(char) else { return false }
        guard char == "," || char == "." else { return true }
        let betweenDigits = index > 0 && index + 1 < chars.count && chars[index - 1].isNumber && chars[index + 1].isNumber
        return !betweenDigits
    }

    /// Only spaces lie between `index` and the next mark.
    private static func markFollows(_ chars: [Character], _ index: Int) -> Bool {
        var cursor = index
        while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
        return cursor < chars.count && isMark(chars, cursor)
    }

    /// The chunks read together: those split only by quotes or brackets.
    private static func phrases(_ parts: [Part]) -> [[Int]] {
        var groups: [[Int]] = []
        for (index, part) in parts.enumerated() {
            guard case .text = part else { continue }
            if let last = groups.last?.last, last == index - 2, case let .mark(mark) = parts[index - 1],
               mark.contains(where: { !$0.isWhitespace }), mark.allSatisfy({ $0.isWhitespace || inline.contains($0) }) {
                groups[groups.count - 1].append(index)
            } else {
                groups.append([index])
            }
        }
        return groups
    }
}
