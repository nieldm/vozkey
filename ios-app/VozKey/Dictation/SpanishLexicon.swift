import Foundation

/// The words Spanish rules alone do not read as espeak-ng does: function words, letter names, symbols and a few
/// spellings, all taken from espeak's output (never from its data files).
nonisolated enum SpanishLexicon {
    /// Said with no stress inside a phrase.
    static let unstressed: Set<String> = [
        "el", "la", "los", "las", "lo", "le", "les", "se", "me", "te", "nos", "os", "mi", "tu", "su", "mis", "tus", "sus",
        "de", "del", "a", "al", "en", "con", "por", "sin", "tras", "y", "e", "o", "u", "que", "si", "quien",
    ]

    /// Said with a secondary stress inside a phrase.
    static let secondary: Set<String> = [
        "nuestro", "nuestra", "nuestros", "nuestras", "vuestro", "vuestra", "vuestros", "vuestras",
        "para", "sobre", "entre", "hasta", "desde", "hacia", "ante", "bajo",
        "como", "cuando", "donde", "porque", "pero", "aunque", "mientras", "cuanto",
    ]

    /// Words read apart from the rules («y» is never stressed, even alone).
    static let words: [String: String] = [
        "y": "i", "méxico": "mˈɛxiko", "iphone": "ˈIfon", "ser": "sˈer", "apple": "ˈapəl", "google": "ɡˈuɡəl",
    ]

    /// The names of the letters, for words with no vowel.
    static let letters: [Character: String] = [
        "a": "ˈa", "b": "bˈe", "c": "θˈe", "d": "dˈe", "e": "ˈe", "f": "ˈɛfe", "g": "xˈe", "h": "ˈaʧe", "i": "ˈi",
        "j": "xˈota", "k": "kˈa", "l": "ˈɛle", "m": "ˈɛme", "n": "ˈɛne", "ñ": "ˈɛɲe", "o": "ˈo", "p": "pˈe", "q": "kˈu",
        "r": "ˈɛre", "s": "ˈɛse", "t": "tˈe", "u": "ˈu", "v": "ˈube", "x": "ˈɛkis", "z": "θˈɛta",
        "w": "ˌube dˈoble",
    ]

    /// Symbols espeak reads as words.
    static let symbols: [Character: String] = [
        "%": "poɾθjˈɛnto", "+": "mˈas", "·": "pˈunto mˈedjo", "/": "bˈara", "=": "iɡwˈal", "$": "dˈolaɾ", "−": "mˈInəs",
    ]

    /// A word spelled out: each letter's name, all but the last with a secondary stress, with no space.
    static func spelled(_ word: [Character]) -> String {
        let names = word.compactMap { letters[$0] }
        guard let last = names.last else { return "" }
        return names.dropLast().map(demoted).joined() + last
    }

    /// Primary stress lowered to secondary; an open ɛ closes to e without it.
    static func demoted(_ phones: String) -> String {
        String(phones.map { $0 == "ˈ" ? "ˌ" : $0 == "ɛ" ? "e" : $0 })
    }

    /// No stress at all.
    static func unstress(_ phones: String) -> String {
        String(phones.compactMap { $0 == "ˈ" || $0 == "ˌ" ? nil : $0 == "ɛ" ? "e" : $0 })
    }
}
