import Foundation

/// One sound read from the spelling: a consonant phone, a vowel letter, or an h between vowels (no diphthong across).
nonisolated enum SpanishSound: Equatable, Sendable {
    case consonant(String)
    /// a e i o u, ü (always its own syllable) or y (an i that closes a diphthong at the end: muy, hoy).
    case vowel(Character, accented: Bool)
    case gap
}

/// Letters → sounds, as a list of spelling rules tried in order at each letter.
nonisolated enum SpanishSpelling {
    private struct Rule: Sendable {
        let letters: String
        let phones: [String]
        var when: @Sendable (_ letters: [Character], _ next: Int, _ index: Int) -> Bool = { _, _, _ in true }
    }

    private static func before(_ set: Set<Character>) -> @Sendable ([Character], Int, Int) -> Bool {
        { letters, next, _ in next < letters.count && set.contains(letters[next]) }
    }

    private static let front = SpanishWord.frontVowels
    private static let atStart: @Sendable ([Character], Int, Int) -> Bool = { _, _, index in index == 0 }
    private static let rules: [Rule] = [
        Rule(letters: "ps", phones: ["s"], when: atStart), Rule(letters: "pn", phones: ["n"], when: atStart),
        Rule(letters: "gn", phones: ["n"], when: atStart), Rule(letters: "mn", phones: ["n"], when: atStart),
        Rule(letters: "ch", phones: ["ʧ"]),
        Rule(letters: "ll", phones: ["ʎ"]),
        Rule(letters: "rr", phones: ["r"]),
        Rule(letters: "sh", phones: ["ʃ"], when: { letters, next, index in index == 0 || next == letters.count }),
        Rule(letters: "ck", phones: ["k"]),
        Rule(letters: "zz", phones: ["ʦ"]),
        Rule(letters: "qu", phones: ["k"], when: before(front)),
        Rule(letters: "gu", phones: ["ɡ"], when: before(front)),
        Rule(letters: "ny", phones: ["ɲ"], when: before(SpanishWord.vowels)),
        Rule(letters: "c", phones: ["θ"], when: before(front)),
        Rule(letters: "c", phones: ["k"]),
        Rule(letters: "g", phones: ["x"], when: before(front)),
        Rule(letters: "g", phones: ["ɡ"]),
        Rule(letters: "x", phones: ["s"], when: atStart),
        Rule(letters: "x", phones: ["k", "s"]),
        Rule(letters: "r", phones: ["r"], when: { letters, _, index in index == 0 || "nls".contains(letters[index - 1]) }),
        Rule(letters: "r", phones: ["ɾ"]),
        Rule(letters: "n", phones: ["ŋ"], when: before(["g", "j", "k"])),
        Rule(letters: "n", phones: ["m"], when: before(["b", "v", "p"])),
        Rule(letters: "n", phones: ["m"], when: { letters, next, _ in
            next + 1 < letters.count && letters[next] == "f" && "rl".contains(letters[next + 1]) }),
        Rule(letters: "p", phones: ["pː"], when: before(["t"])),
        Rule(letters: "j", phones: ["x"]), Rule(letters: "z", phones: ["θ"]), Rule(letters: "ñ", phones: ["ɲ"]),
        Rule(letters: "v", phones: ["b"]), Rule(letters: "q", phones: ["k"]), Rule(letters: "ç", phones: ["s"]),
    ]

    /// The letters that stand for their own phone.
    private static let plain: Set<Character> = ["b", "d", "f", "k", "l", "m", "n", "p", "s", "t", "w"]
    private static let accents: [Character: Character] = ["á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u"]
    private static let folded: [Character: Character] = [
        "à": "a", "â": "a", "ä": "a", "è": "e", "ê": "e", "ë": "e", "ì": "i", "î": "i", "ï": "i",
        "ò": "o", "ô": "o", "ö": "o", "ù": "u", "û": "u",
    ]

    static func sounds(_ word: [Character]) -> [SpanishSound] {
        let letters = word.map { folded[$0] ?? $0 }
        var out: [SpanishSound] = []
        var index = 0
        while index < letters.count {
            let letter = letters[index]
            if let plainVowel = accents[letter] {
                out.append(.vowel(plainVowel, accented: true))
            } else if "aeiouü".contains(letter) {
                out.append(.vowel(letter, accented: false))
            } else if letter == "y" {
                let beforeVowel = index + 1 < letters.count && SpanishWord.vowels.contains(letters[index + 1])
                out.append(beforeVowel ? .consonant("ʝ") : .vowel("y", accented: false))
            } else if letter == "h" {
                let between = index + 1 < letters.count && SpanishWord.vowels.contains(letters[index + 1])
                if between, case .vowel = out.last { out.append(.gap) }
            } else if let rule = rules.first(where: { matches($0, letters, at: index) }) {
                out += rule.phones.map(SpanishSound.consonant)
                index += rule.letters.count
                continue
            } else if plain.contains(letter) {
                out.append(.consonant(String(letter)))
            }
            index += 1
        }
        return out
    }

    private static func matches(_ rule: Rule, _ letters: [Character], at index: Int) -> Bool {
        let end = index + rule.letters.count
        guard end <= letters.count, String(letters[index..<end]) == rule.letters else { return false }
        return rule.when(letters, end, index)
    }
}

/// Sounds → syllables: vowels grouped into nuclei (diphthongs or hiatus), consonants shared out between them.
nonisolated enum SpanishSyllabifier {
    /// Consonant pairs that begin a syllable: pr, bl, tr…
    private static let clusterFirst: Set<String> = ["p", "b", "f", "k", "ɡ", "t", "d"]
    private static let liquids: Set<String> = ["l", "ɾ", "r"]

    static func split(_ sounds: [SpanishSound]) -> [SpanishSyllable] {
        var syllables: [SpanishSyllable] = []
        var pending: [String] = []
        var afterGap = false
        for sound in sounds {
            switch sound {
            case let .consonant(phone):
                pending.append(phone)
            case .gap:
                afterGap = true
            case let .vowel(letter, accented):
                if afterGap || !pending.isEmpty || !join(letter, accented, to: &syllables) {
                    startSyllable(letter, accented, consonants: pending, in: &syllables)
                }
                pending = []
                afterGap = false
            }
        }
        if !pending.isEmpty, !syllables.isEmpty { syllables[syllables.count - 1].coda += pending }
        return syllables.enumerated().map { finish($1, first: $0 == 0) }
    }

    /// Adds a vowel to the syllable before when they make a diphthong; false for a hiatus.
    private static func join(_ letter: Character, _ accented: Bool, to syllables: inout [SpanishSyllable]) -> Bool {
        guard var last = syllables.last, last.offglide == nil, last.coda.isEmpty,
              letter != "ü", last.vowel != "ü" else { return false }
        let weak = !accented && "iuy".contains(letter)
        let lastWeak = !last.accented && "iuy".contains(last.vowel) && last.glide.isEmpty
        if lastWeak, !(last.vowel == "u" && letter == "y") {
            last.glide = String(last.vowel)
            last.vowel = letter == "y" ? "i" : letter
            last.accented = accented
        } else if weak, !last.accented {
            last.offglide = letter == "y" ? "i" : letter
        } else {
            return false
        }
        syllables[syllables.count - 1] = last
        return true
    }

    private static func startSyllable(_ letter: Character, _ accented: Bool, consonants: [String],
                                      in syllables: inout [SpanishSyllable]) {
        var onset = consonants
        if !syllables.isEmpty {
            let keep = onsetLength(consonants)
            syllables[syllables.count - 1].coda += consonants.dropLast(keep)
            onset = Array(consonants.suffix(keep))
        }
        syllables.append(SpanishSyllable(onset: onset, vowel: letter == "y" ? "i" : letter, accented: accented))
    }

    /// How many of the consonants between two vowels begin the second syllable.
    private static func onsetLength(_ consonants: [String]) -> Int {
        guard consonants.count >= 2 else { return consonants.count }
        let pair = consonants.suffix(2)
        return clusterFirst.contains(pair.first!) && (pair.last == "ɾ" || pair.last == "l") ? 2 : 1
    }

    /// A rising glide is j or w. After a liquid it stays i or u: u after any, i after one that follows a consonant,
    /// is a trill or starts the word (cria-, rie-, lien-; but fa-mi-lia). ü is said u.
    private static func finish(_ syllable: SpanishSyllable, first: Bool) -> SpanishSyllable {
        var out = syllable
        if out.vowel == "ü" { out.vowel = "u" }
        guard let glide = syllable.glide.first else { return out }
        let afterLiquid = syllable.onset.last.map(liquids.contains) ?? false
        let keepsVowel = afterLiquid && (glide == "u" || syllable.onset.count > 1 || syllable.onset.last == "r" || first)
        if !keepsVowel { out.glide = glide == "i" ? "j" : "w" }
        return out
    }
}
