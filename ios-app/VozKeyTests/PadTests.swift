import Foundation
import Testing
@testable import VozKey

struct PadTests {
    @Test func appPageShowsFirstAndOnlyInItsApp() {
        let global = PadButton(title: "Enter", symbol: "return", action: .keys([KeyCombo(modifiers: 0, key: 0x28)]))
        var wow = PadButton(title: "Montura", symbol: "star", action: .keys([KeyCombo(modifiers: 0, key: HIDKey.code("1"))]))
        wow.app = "World of Warcraft"
        #expect(PadStore.visible([global, wow], focus: "World of Warcraft: Forever").map(\.title) == ["Montura", "Enter"])
        #expect(PadStore.visible([global, wow], focus: "Ghostty").map(\.title) == ["Enter"])
    }

    @Test func hostActionWireFormat() {
        let data = VozKeyProtocol.hostAction(target: 0xFF, HostAction(kind: .openApp, argument: "Safari"))
        #expect([UInt8](data) == [0x0E, 0xFF, 0x01] + Array("Safari".utf8))
        let long = VozKeyProtocol.hostAction(target: 1, HostAction(kind: .runShortcut, argument: String(repeating: "á", count: 50)))
        #expect(long.count == 3 + 64)
    }

    @Test func buttonsSurviveSaveAndLoad() {
        let defaults = UserDefaults(suiteName: "PadTests")!
        defaults.removePersistentDomain(forName: "PadTests")
        let store = PadStore(defaults: defaults, key: "pad")
        store.items = [PadButton(title: "Salida", symbol: "headphones", action: .host(HostAction(kind: .audioOutput, argument: "AirPods")))]
        #expect(PadStore(defaults: defaults, key: "pad").items == store.items)
    }
}
