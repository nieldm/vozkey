import Foundation
import Testing
@testable import VozKey

struct ShortcutTests {
    let quit = Shortcut(phrase: "cerrar app", steps: [KeyCombo(modifiers: KeyCombo.gui, key: 0x14)],
                        variants: [1: [KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)]])
    let send = Shortcut(phrase: "enviar", combo: KeyCombo(modifiers: KeyCombo.ctrl, key: 0x28))

    @Test func phraseAtEnd() {
        let r = VoiceCommand.parse("Hasta luego, Cerrar App.", shortcuts: [quit])
        #expect(r?.command == .shortcut(quit))
        #expect(r?.before == "Hasta luego")
    }

    @Test func notAtEndIsText() {
        #expect(VoiceCommand.parse("voy a cerrar app ahora", shortcuts: [quit]) == nil)
        #expect(VoiceCommand.parse("descerrar app", shortcuts: [quit])?.command != .shortcut(quit))
    }

    @Test func shortcutShadowsBuiltIn() {
        #expect(VoiceCommand.parse("hola enviar", shortcuts: [send])?.command == .shortcut(send))
        #expect(VoiceCommand.parse("hola enviar", shortcuts: [])?.command == .send)
    }

    @Test func variantPerTarget() {
        #expect(quit.steps(for: 0) == quit.steps)
        #expect(quit.steps(for: 1).first?.modifiers == KeyCombo.alt)
    }

    @Test func spanCoversPhrase() {
        let text = "adiós cerrar app"
        let span = VoiceCommand.match(text, shortcuts: [quit])?.span
        #expect(span == 6..<16)
    }

    @Test func wire() {
        #expect(VozKeyProtocol.keyCombo(target: 0xFF, quit.steps) == Data([0x0D, 0xFF, 0x08, 0x14]))
        #expect(Shortcut.display(quit.steps) == "⌘Q")
        let clearAll = [KeyCombo(modifiers: KeyCombo.gui, key: 0x04), KeyCombo(modifiers: 0, key: 0x4C)]
        #expect(VozKeyProtocol.keyCombo(target: 2, clearAll) == Data([0x0D, 2, 0x08, 0x04, 0x00, 0x4C]))
        #expect(Shortcut.display(clearAll) == "⌘A → Del ⌦")
    }

    @Test func defaultsDecode() throws {
        let data = try JSONEncoder().encode(Shortcut.defaults)
        #expect(try JSONDecoder().decode([Shortcut].self, from: data) == Shortcut.defaults)
    }
}

struct ShortcutStoreTests {
    @Test func savesToItsOwnDefaults() throws {
        let suite = try #require(UserDefaults(suiteName: "ShortcutStoreTests-\(UUID())"))
        let standardBefore = UserDefaults.standard.data(forKey: "VozKeyShortcuts.v2")
        let mine = [Shortcut(phrase: "solo aquí", combo: KeyCombo(modifiers: 0, key: 0x28))]

        ShortcutStore(defaults: suite).items = mine

        #expect(UserDefaults.standard.data(forKey: "VozKeyShortcuts.v2") == standardBefore)
        #expect(ShortcutStore(defaults: suite).items == mine)
    }
}

struct OpeningPunctuationTests {
    @Test func questionAroundCommandLeavesNoStray() {
        let quit = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: 0x14))
        #expect(VoiceCommand.parse("Hola. ¿Cerrar app?", shortcuts: [quit])?.before == "Hola.")
        #expect(VoiceCommand.parse("Listo, ¡enviar!", shortcuts: [])?.before == "Listo")
    }
}

struct StopCommandTests {
    @Test func stopWords() {
        #expect(VoiceCommand.parse("eso es todo, parar", shortcuts: [])?.command == .stop)
        #expect(VoiceCommand.parse("vale, deja de escuchar.", shortcuts: [])?.before == "vale")
        #expect(VoiceCommand.parse("Dejar de escuchar", shortcuts: [])?.command == .stop)
        #expect(VoiceCommand.parse("no voy a parar de reír", shortcuts: []) == nil)
    }
}

struct SegmentTests {
    let enter = KeyCombo(modifiers: 0, key: 0x28)

    @Test func textFirstWithoutMarker() {
        #expect(Shortcut.segments([enter]) == [.text, .keys([enter])])
    }

    @Test func markerPlacesText() {
        #expect(Shortcut.segments([enter, .dictatedText, enter]) == [.keys([enter]), .text, .keys([enter])])
        #expect(Shortcut.segments([.dictatedText, enter]) == [.text, .keys([enter])])
    }

    @Test func markerNeverReachesTheBoard() {
        #expect(KeyCombo.dictatedText.isDictatedText)
        #expect(Shortcut.display([enter, .dictatedText, enter]) == "Enter → texto → Enter")
    }
}

struct FixedTextTests {
    let enter = KeyCombo(modifiers: 0, key: 0x28)

    @Test func whisperSequence() {
        let steps = [enter, .fixed("/w Ana "), .dictatedText, enter]
        #expect(Shortcut.segments(steps) == [.keys([enter]), .fixed("/w Ana "), .text, .keys([enter])])
        #expect(Shortcut.display(steps) == "Enter → «/w Ana » → texto → Enter")
    }

    @Test func fixedWithoutDictatedTypesTextFirst() {
        #expect(Shortcut.segments([.fixed("gg")]) == [.text, .fixed("gg")])
    }

    @Test func oldSavedStepsStillDecode() throws {
        let old = #"{"modifiers":8,"key":20}"#.data(using: .utf8)!
        #expect(try JSONDecoder().decode(KeyCombo.self, from: old) == KeyCombo(modifiers: 8, key: 20))
    }
}
