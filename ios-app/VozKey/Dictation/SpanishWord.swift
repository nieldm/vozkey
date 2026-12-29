import Foundation

/// How a syllable is stressed, as espeak-ng marks it: ˈ primary, ˌ secondary.
nonisolated enum SpanishStress: Sendable {
    case unstressed, secondary, primary

    var mark: String {
        switch self {
        case .unstressed: ""
        case .secondary: "ˌ"
        case .primary: "ˈ"
        }
    }
}

/// One syllable of a spoken word. `glide` is the rising one (j w, or i u after a liquid), `vowel` the nucleus as
/// written (a e i o u, or the merged diphthongs I A W of kittenml), `coda` the falling glide and consonants.
nonisolated struct SpanishSyllable: Sendable {
    var onset: [String] = []
    var glide = ""
    var vowel: Character
    var offglide: Character?
    var coda: [String] = []
    var stress = SpanishStress.unstressed
    /// The written vowel carries an accent (á é í ó ú): it takes the stress.
    var accented = false
}

/// A word spelled in Spanish → its phonemes with stress marks, by the rules of Spanish spelling and stress.
/// The voiced stops stay b d ɡ: `SpanishSounds` softens them by the sounds around, across words.
nonisolated enum SpanishWord {
    static let vowels: Set<Character> = ["a", "e", "i", "o", "u", "á", "é", "í", "ó", "ú", "ü"]
    static let frontVowels: Set<Character> = ["e", "i", "é", "í"]

    /// The phonemes of `word`, lowercase letters only.
    static func phonemes(_ word: String) -> String {
        if let known = SpanishLexicon.words[word] { return known }
        let letters = Array(word)
        guard letters.contains(where: { vowels.contains($0) || $0 == "y" }) else {
            return SpanishLexicon.spelled(letters)
        }
        if let first = letters.first, letters.count > 2, !canStart(letters), let name = SpanishLexicon.letters[first] {
            return name + phonemes(String(letters.dropFirst()))
        }
        if word.hasSuffix("mente"), case let stem = String(word.dropLast(5)), syllables(stem).count >= 2 {
            return render(syllables(stem)) + "mˈente"
        }
        return render(syllables(word))
    }

    /// Two letters a Spanish word can start with; espeak spells the first letter of the others (JSON, Xcode).
    private static let starts: Set<String> = [
        "pl", "pr", "bl", "br", "fl", "fr", "tr", "dr", "cl", "cr", "gl", "gr", "kl", "kr", "ll", "rr", "ch", "qu", "gu",
        "ps", "pn", "gn", "mn", "sh", "th", "ph", "wh",
    ]

    private static func canStart(_ letters: [Character]) -> Bool {
        let pair = letters.prefix(2)
        guard let first = pair.first, let second = pair.last else { return true }
        let open = vowels.union(["y", "h", "w"])
        return open.contains(first) || open.contains(second) || first == "s" || starts.contains(String(pair))
    }

    /// The syllables of `word` with their stress.
    static func syllables(_ word: String) -> [SpanishSyllable] {
        var syllables = SpanishSyllabifier.split(SpanishSpelling.sounds(Array(word)))
        guard !syllables.isEmpty else { return [] }
        let primary = syllables.firstIndex(where: \.accented) ?? defaultStress(word, count: syllables.count)
        syllables[primary].stress = .primary
        splitStressedGlide(&syllables, at: primary)
        addSecondaryStress(&syllables)
        return syllables
    }

    /// Words ending in a vowel, n, m, or s after a vowel or n, stress the next to last syllable; the others, the last.
    private static func defaultStress(_ word: String, count: Int) -> Int {
        guard count > 1, let last = word.last, let before = word.dropLast().last else { return count - 1 }
        let afterVowel = vowels.contains(before)
        let endsSoft = "aeiou".contains(last) || "nm".contains(last) && afterVowel || last == "s" && (afterVowel || before == "n")
            || last == "y" && !afterVowel
        return endsSoft ? count - 2 : count - 1
    }

    /// A final n takes the place of the next word's first sound: m before b v p and f + liquid, ŋ before g.
    static func assimilatingFinalN(_ phones: String, spelling: String, before next: String) -> String {
        guard spelling.hasSuffix("n"), phones.hasSuffix("n"), let first = next.first else { return phones }
        let liquid = next.dropFirst().first.map { $0 == "r" || $0 == "l" } ?? false
        let nasal: String? = "bvp".contains(first) || first == "f" && liquid ? "m" : first == "g" ? "ŋ" : nil
        return nasal.map { String(phones.dropLast()) + $0 } ?? phones
    }

    /// After a liquid, i or u before the stressed vowel is a syllable of its own: Ga-bri-e-la, a-flu-en-te.
    private static func splitStressedGlide(_ syllables: inout [SpanishSyllable], at index: Int) {
        let syllable = syllables[index]
        guard syllable.glide == "i" || syllable.glide == "u", let glide = syllable.glide.first else { return }
        var stressed = syllable
        stressed.onset = []
        stressed.glide = ""
        syllables[index] = SpanishSyllable(onset: syllable.onset, vowel: glide)
        syllables.insert(stressed, at: index + 1)
    }

    /// Secondary stress on every other syllable from the first, short of the one before the primary, and on every
    /// other syllable after the primary, short of the last.
    private static func addSecondaryStress(_ syllables: inout [SpanishSyllable]) {
        guard let primary = syllables.firstIndex(where: { $0.stress == .primary }) else { return }
        for index in stride(from: 0, to: primary - 1, by: 2) { syllables[index].stress = .secondary }
        for index in stride(from: primary + 2, to: syllables.count - 1, by: 2) { syllables[index].stress = .secondary }
    }

    /// The falling diphthongs as espeak writes them, then kittenml's merges (a^ɪ → I, e^ɪ → A, a^ʊ → W).
    private static let diphthongs: [String: String] = [
        "ai": "I", "ei": "A", "oi": "oɪ", "ui": "uj", "au": "W", "eu": "eʊ", "ou": "ow",
    ]

    static func render(_ syllables: [SpanishSyllable]) -> String {
        var out = ""
        for (index, syllable) in syllables.enumerated() {
            out += syllable.onset.joined() + syllable.glide + syllable.stress.mark
            if let off = syllable.offglide {
                out += diphthongs["\(syllable.vowel)\(off)"] ?? "\(syllable.vowel)\(off)"
            } else {
                let next = syllables.dropFirst(index + 1).first
                out += isOpenE(syllable, nextOnset: next?.onset ?? []) ? "ɛ" : String(syllable.vowel)
            }
            out += syllable.coda.joined()
        }
        return out
    }

    /// A stressed e closed by n before another consonant is open: gente, entre, tengo.
    private static func isOpenE(_ syllable: SpanishSyllable, nextOnset: [String]) -> Bool {
        guard syllable.stress == .primary, syllable.vowel == "e", !syllable.accented, let first = syllable.coda.first,
              first == "n" || first == "ŋ" else { return false }
        return syllable.coda.count > 1 || !nextOnset.isEmpty
    }
}
