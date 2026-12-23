import Foundation

extension VoiceCommand {
    /// The commands of a finalized phrase, and the text said before them in that phrase.
    /// A bare command («publicar», «intro») only counts said on its own, between pauses, so
    /// «quiero publicar» or «…y luego borrar» are written. A command that starts with «VozKey»
    /// also counts at the end of a phrase, since nobody says the name by chance, and the name
    /// is heard by its sound: «Bosque descartar» or «voz que deshacer» run.
    static func isolated(_ segment: String, shortcuts: [Shortcut] = ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                         lexicon: CommandLexicon = .current) -> (commands: [VoiceCommand], before: String)? {
        if let chain = parseChain(segment, shortcuts: shortcuts, lexicon: lexicon), chain.before.isEmpty {
            return (chain.commands, "")
        }
        // Try each spot where something like «VozKey» was heard, the last first.
        let words = segment.split(whereSeparator: \.isWhitespace)
        for start in words.indices.reversed() {
            for count in [2, 1] where start + count < words.count {
                let name = words[start..<(start + count)].joined(separator: " ")
                guard sounds(name, like: "vozkey") else { continue }
                let head = words[..<start].joined(separator: " ")
                let tail = words[(start + count)...].joined(separator: " ")
                guard let chain = parseChain("vozkey " + tail, shortcuts: shortcuts, lexicon: lexicon), chain.before.isEmpty else { continue }
                return (chain.commands, clean(head))
            }
        }
        return nil
    }

    /// Whether `a` and `b` sound alike in Spanish: their sound keys are at most one letter apart.
    static func sounds(_ a: String, like b: String) -> Bool {
        let x = Array(soundKey(a)), y = Array(soundKey(b))
        guard abs(x.count - y.count) <= 1, x.count >= 3 else { return false }
        return distance(x, y) <= 1
    }

    /// The letters of `s` as Spanish says them: «Vozkey», «Bosque» and «boz qui» give «boskei», «boske», «boski».
    static func soundKey(_ s: String) -> String {
        var t = fold(s).lowercased().replacingOccurrences(of: " ", with: "")
        for (from, to) in [("qu", "k"), ("ce", "se"), ("ci", "si"), ("ll", "i"), ("ey", "ei"), ("y", "i"),
                           ("v", "b"), ("w", "b"), ("z", "s"), ("c", "k"), ("q", "k"), ("h", "")] {
            t = t.replacingOccurrences(of: from, with: to)
        }
        // Doubled letters sound as one.
        return t.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }

    private static func distance(_ x: [Character], _ y: [Character]) -> Int {
        var row = Array(0...y.count)
        for i in 1...max(x.count, 1) where !x.isEmpty {
            var next = [i] + Array(repeating: 0, count: y.count)
            for j in 1...max(y.count, 1) where !y.isEmpty {
                next[j] = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            row = next
        }
        return row[y.count]
    }

    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"[\s,;:¿¡«(\"]+$"#, with: "", options: .regularExpression)
    }
}
