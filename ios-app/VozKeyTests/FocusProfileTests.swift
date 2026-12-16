import Testing
@testable import VozKey

struct FocusProfileTests {
    @Test func partialNameMatches() {
        #expect(FocusProfiles.matches("World of Warcraft: Forever", "world of warcraft"))
        #expect(!FocusProfiles.matches("Steam", "World of Warcraft"))
        #expect(!FocusProfiles.matches(nil, "World of Warcraft"))
        #expect(!FocusProfiles.matches("Steam", "  "))
    }

    @Test func appShortcutOnlyInItsApp() {
        var wow = Shortcut(phrase: "invitar", combo: KeyCombo(modifiers: 0, key: HIDKey.code("Enter")))
        wow.app = "World of Warcraft"
        #expect(wow.applies(focus: "World of Warcraft: Forever"))
        #expect(!wow.applies(focus: "Steam"))
        #expect(!wow.applies(focus: nil))
    }

    @Test func appShortcutWinsOverGlobalWithSamePhrase() {
        let global = Shortcut(phrase: "cerrar", combo: KeyCombo(modifiers: KeyCombo.gui, key: HIDKey.code("Q")))
        var wow = Shortcut(phrase: "cerrar", combo: KeyCombo(modifiers: 0, key: HIDKey.code("Esc")))
        wow.app = "World of Warcraft"
        let store = ShortcutStore()
        store.items = [global, wow]
        let active = store.active(focus: "World of Warcraft: Forever")
        guard case .shortcut(let s)? = VoiceCommand.match("hola cerrar", shortcuts: active)?.command else {
            Issue.record("no match"); return
        }
        #expect(s.id == wow.id)
        guard case .shortcut(let g)? = VoiceCommand.match("hola cerrar", shortcuts: store.active(focus: "Safari"))?.command else {
            Issue.record("no match"); return
        }
        #expect(g.id == global.id)
    }
}
