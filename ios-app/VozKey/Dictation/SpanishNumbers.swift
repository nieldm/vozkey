import Foundation

/// Digits → the Spanish number words espeak-ng says for them: cardinals, decimals with «coma» or «punto», digits one
/// by one after a leading zero. Each piece is one spoken word; b d ɡ stay underlying, as in `SpanishWord`.
nonisolated enum SpanishNumbers {
    struct Piece: Sendable {
        var phones: String
        /// How it follows the piece before: a space, nothing (glued) or a pause (b d ɡ start hard again).
        var joint = SpanishJoint.space
        /// Its secondary stress drops right after a stressed syllable: cuatrocientos, veinti-…
        var yields = false
    }

    private static let units = ["θˈeɾo", "ˈuno", "dˈos", "tɾˈes", "kwˈatɾo", "θˈinko", "sˈAs", "sjˈete", "ˈoʧo", "nwˈebe"]
    private static let teens = ["djˈɛθ", "ˈonθe", "dˈoθe", "tɾˈeθe", "katˈoɾθe", "kˈinθe"]
    private static let tens = ["", "", "bˈAnte", "tɾˈAnta", "kwaɾˈɛnta", "θinkwˈɛnta", "sɛsˈɛnta", "sɛtˈɛnta", "oʧˈɛnta",
                               "nobˈɛnta"]
    /// 400 and 800 lose their secondary stress after «mil»; 700 and 900 keep it.
    private static let yieldingHundreds: Set<Int> = [4, 8]
    private static let hundreds = ["", "", "dosθjˈentos", "tɾesθjˈentos", "kwˌatɾoθjˈentos", "kinjˈɛntos", "sAsθjˈentos",
                                   "sˌeteθjˈɛntos", "ˌoʧoθjˈentos", "nˌobeθjˈɛntos"]

    /// The pieces of a numeral token: digits, with a decimal comma or point, or dots between thousands.
    static func read(_ token: String) -> [Piece] {
        var pieces: [Piece]
        if token.range(of: #"^\d{1,3}(\.\d{3})+$"#, options: .regularExpression) != nil {
            pieces = cardinal(Int(token.replacingOccurrences(of: ".", with: "")) ?? 0, pauseAfterThousands: true)
        } else if let separator = token.firstIndex(where: { $0 == "," || $0 == "." }) {
            pieces = decimal(String(token[..<separator]), comma: token[separator] == ",",
                             String(token[token.index(after: separator)...]))
        } else {
            pieces = whole(token)
        }
        return yieldAfterStress(pieces)
    }

    /// A run of digits: one by one when it starts with 0, else a cardinal.
    private static func whole(_ digits: String) -> [Piece] {
        guard digits.count > 1, digits.hasPrefix("0") else {
            let number = Int(digits) ?? 0
            return cardinal(number, pauseAfterThousands: number >= 10000)
        }
        return digits.compactMap(\.wholeNumberValue).map { Piece(phones: units[$0]) }
    }

    private static func decimal(_ integer: String, comma: Bool, _ fraction: String) -> [Piece] {
        let left = whole(integer)
        let zeros = fraction.prefix { $0 == "0" }.count
        let right = zeros < fraction.count ? whole(String(fraction.dropFirst(zeros))) : []
        let afterStress = left.last.map { endsStressed($0.phones) } ?? false
        let nextStressed = zeros == 0 && (right.first.map { startsStressed($0.phones) } ?? false)
        var word: String
        switch (comma, afterStress, nextStressed) {
        case (true, false, _): word = "kˌoma"
        case (true, true, true): word = "koma"
        case (true, true, false): word = "komˌa"
        case (false, false, _): word = "pˌunto"
        case (false, true, _): word = "punto"
        }
        word += String(repeating: units[0], count: zeros)
        return left + [Piece(phones: word)] + right
    }

    /// `pauseAfterThousands`: numbers from 10 000 up pause after «mil».
    private static func cardinal(_ number: Int, pauseAfterThousands: Bool) -> [Piece] {
        switch number {
        case 1_000_000...:
            let millions = number / 1_000_000
            let head = millions == 1 ? [Piece(phones: "ˈunmiʝˈon")]
                : cardinal(millions, pauseAfterThousands: pauseAfterThousands) + [Piece(phones: "miʝˈones")]
            return head + rest(number % 1_000_000, pause: true, pauseAfterThousands: pauseAfterThousands)
        case 1000...:
            let thousands = number / 1000
            let head = (thousands == 1 ? [] : cardinal(thousands, pauseAfterThousands: false)) + [Piece(phones: "mˈil")]
            return head + rest(number % 1000, pause: pauseAfterThousands, pauseAfterThousands: false)
        case 100...:
            let remainder = number % 100
            let head = number / 100 == 1 ? (remainder == 0 ? "θjˈen" : "θjˈento") : hundreds[number / 100]
            return [Piece(phones: head, yields: yieldingHundreds.contains(number / 100))]
                + rest(remainder, pause: false, pauseAfterThousands: false)
        default:
            return [belowHundred(number)]
        }
    }

    /// What follows «millón», «mil» or «ciento»: nothing for 0.
    private static func rest(_ number: Int, pause: Bool, pauseAfterThousands: Bool) -> [Piece] {
        guard number > 0 else { return [] }
        var pieces = cardinal(number, pauseAfterThousands: pauseAfterThousands)
        if pause { pieces[0].joint = .pause }
        return pieces
    }

    private static func belowHundred(_ number: Int) -> Piece {
        switch number {
        case ..<10: Piece(phones: units[number])
        case ..<16: Piece(phones: teens[number - 10])
        case ..<20: Piece(phones: "djˌɛθi" + units[number - 10])
        case 20: Piece(phones: tens[2])
        case ..<30: Piece(phones: "bˌAnti" + units[number - 20], yields: true)
        case _ where number % 10 == 0: Piece(phones: tens[number / 10])
        default: Piece(phones: tens[number / 10].replacingOccurrences(of: "ˈ", with: "ˌ") + "i" + units[number % 10])
        }
    }

    /// Without a pause between them, a yielding secondary stress drops right after a stressed syllable.
    private static func yieldAfterStress(_ pieces: [Piece]) -> [Piece] {
        var out = pieces
        for index in out.indices.dropFirst() where out[index].yields && out[index].joint != .pause
            && endsStressed(out[index - 1].phones) {
            out[index].phones = out[index].phones.replacingOccurrences(of: "ˌ", with: "")
        }
        return out
    }

    /// The last vowel is stressed (ˈ or ˌ).
    private static func endsStressed(_ phones: String) -> Bool {
        let chars = Array(phones)
        guard let vowel = chars.lastIndex(where: isVowel), vowel > 0 else { return false }
        return "ˈˌ".contains(chars[vowel - 1])
    }

    /// The first vowel has the primary stress.
    private static func startsStressed(_ phones: String) -> Bool {
        let chars = Array(phones)
        guard let vowel = chars.firstIndex(where: isVowel), vowel > 0 else { return false }
        return chars[vowel - 1] == "ˈ"
    }

    private static func isVowel(_ c: Character) -> Bool { "aeiouɛAIWO".contains(c) }
}
