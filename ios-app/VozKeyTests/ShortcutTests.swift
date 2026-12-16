import Foundation
import Testing
@testable import VozKey

struct ShortcutTests {
    let quit = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: 0x14),
                        variants: [1: KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)])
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
        #expect(quit.combo(for: 0) == quit.combo)
        #expect(quit.combo(for: 1).modifiers == KeyCombo.alt)
    }

    @Test func spanCoversPhrase() {
        let text = "adiós cerrar app"
        let span = VoiceCommand.match(text, shortcuts: [quit])?.span
        #expect(span == 6..<16)
    }

    @Test func wire() {
        #expect(VozKeyProtocol.keyCombo(target: 0xFF, quit.combo) == Data([0x0D, 0xFF, 0x08, 0x14]))
        #expect(quit.combo.display == "⌘Q")
    }

    @Test func defaultsDecode() throws {
        let data = try JSONEncoder().encode(Shortcut.defaults)
        #expect(try JSONDecoder().decode([Shortcut].self, from: data) == Shortcut.defaults)
    }
}

struct OpeningPunctuationTests {
    @Test func questionAroundCommandLeavesNoStray() {
        let quit = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: 0x14))
        #expect(VoiceCommand.parse("Hola. ¿Cerrar app?", shortcuts: [quit])?.before == "Hola.")
        #expect(VoiceCommand.parse("Listo, ¡enviar!", shortcuts: [])?.before == "Listo")
    }
}
