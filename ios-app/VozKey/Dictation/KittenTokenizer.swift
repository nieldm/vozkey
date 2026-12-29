import Foundation

/// What Kitten TTS reads in one run: the phonemes, their ids for the model and the row of the voice pack.
nonisolated struct KittenChunk: Equatable, Sendable {
    let phonemes: String
    let inputIDs: [Int64]
    let styleRow: Int
}

/// Spanish text → the chunks kittenml feeds Kitten TTS 2 nano: the whole text when its phonemes fit in 350,
/// else its sentences packed up to 350 phonemes; ids from the model's `vocab.json`, wrapped as [0] … [10, 0].
nonisolated struct KittenTokenizer: Sendable {
    static let maxPhonemes = 350
    /// The voice pack has one row per input length, up to this one.
    static let lastStyleRow = 509
    private static let start: Int64 = 0
    private static let end: Int64 = 10

    let vocab: [Character: Int64]

    init(vocab: [Character: Int64]) {
        self.vocab = vocab
    }

    /// The vocab of a model folder: `{"symbol": id, …}`.
    init(vocabURL: URL) throws {
        let symbols = try JSONDecoder().decode([String: Int64].self, from: Data(contentsOf: vocabURL))
        self.init(vocab: Dictionary(symbols.compactMap { key, id in key.count == 1 ? (key.first!, id) : nil },
                                    uniquingKeysWith: { first, _ in first }))
    }

    func chunks(_ text: String) -> [KittenChunk] {
        phonemeChunks(text).map { phonemes in
            let ids = [Self.start] + phonemes.compactMap { vocab[$0] } + [Self.end, Self.start]
            return KittenChunk(phonemes: phonemes, inputIDs: ids, styleRow: min(ids.count - 1, Self.lastStyleRow))
        }
    }

    /// Symbols outside the vocab are dropped before anything is measured, as kittenml does.
    private func phonemize(_ text: String) -> String {
        SpanishG2P.phonemes(text).filter { vocab[$0] != nil }
    }

    private func phonemeChunks(_ text: String) -> [String] {
        let whole = phonemize(text)
        guard whole.unicodeScalars.count > Self.maxPhonemes else { return whole.isEmpty ? [] : [whole] }
        var chunks: [String] = []
        var current = ""
        for sentence in Self.sentences(text) {
            for piece in Self.wrap(phonemize(sentence)) {
                if !current.isEmpty, current.unicodeScalars.count + 1 + piece.unicodeScalars.count > Self.maxPhonemes {
                    chunks.append(current)
                    current = piece
                } else {
                    current = (current + " " + piece).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// The text cut at the spaces after . ! ? …
    private static func sentences(_ text: String) -> [String] {
        let chars = Array(text)
        var out: [String] = []
        var start = 0
        var index = 0
        while index < chars.count {
            index += 1
            guard ".!?…".contains(chars[index - 1]), index < chars.count, chars[index].isWhitespace else { continue }
            out.append(String(chars[start..<index]))
            while index < chars.count, chars[index].isWhitespace { index += 1 }
            start = index
        }
        out.append(String(chars[start...]))
        return out.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// One phoneme string cut at spaces into pieces of at most 350.
    private static func wrap(_ phonemes: String) -> [String] {
        var rest = Array(phonemes.unicodeScalars)
        var out: [String] = []
        while rest.count > maxPhonemes {
            let space = rest[..<maxPhonemes].lastIndex(of: " ").flatMap { $0 > 0 ? $0 : nil } ?? maxPhonemes
            out.append(String(String.UnicodeScalarView(rest[..<space])))
            rest = Array(String(String.UnicodeScalarView(rest[space...])).trimmingCharacters(in: .whitespaces).unicodeScalars)
        }
        if !rest.isEmpty { out.append(String(String.UnicodeScalarView(rest))) }
        return out
    }
}
