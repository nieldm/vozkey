import Foundation
import Testing
@testable import VozKey

struct SlotCacheTests {
    typealias Target = VozKeyProtocol.Target

    let old = UUID()
    let new = UUID()

    func target(_ id: UInt8, paired: Bool = true, icon: String = "", name: String = "") -> Target {
        var t = Target(id: id, connected: true, icon: icon, name: name)
        t.paired = paired
        return t
    }

    @Test func aBoardsHuecosShowDisconnectedWhileItIsAway() {
        let cache = SlotCache(storage: InMemoryStorage())
        var mac = target(0, icon: "🍎", name: "Mac")
        mac.chat = true
        mac.layout = .usMac
        _ = cache.save([mac, target(1, paired: false)], of: old)

        let shown = cache.slots(of: old)
        #expect(shown.map(\.name) == ["Mac", ""])
        #expect(shown.allSatisfy { !$0.connected })
        #expect(shown[0].chat && shown[0].layout == .usMac && shown[0].paired)
        #expect(!shown[1].paired)
        #expect(cache.slots(of: new).isEmpty)
    }

    @Test func aNewBoardGetsEachHuecoOnceItIsPaired() {
        let storage = InMemoryStorage()
        var deck = target(1, icon: "🎮", name: "Deck")
        deck.wakeOnly = true
        deck.mandoOff = true
        _ = SlotCache(storage: storage).save([target(0, icon: "🍎", name: "Mac"), deck], of: old)

        let cache = SlotCache(storage: storage)
        #expect(cache.save([target(0, paired: false), target(1, paired: false)], of: new).isEmpty)

        let writes = cache.save([target(0, paired: false), target(1)], of: new)
        #expect(writes == [VozKeyProtocol.setName(slot: 1, "Deck"), VozKeyProtocol.setIcon(slot: 1, "🎮"),
                           VozKeyProtocol.setChatMode(slot: 1, false), VozKeyProtocol.setWakeOnly(slot: 1, true),
                           VozKeyProtocol.setMando(slot: 1, false)])

        // Cleared by the user afterwards: not restored again.
        #expect(cache.save([target(0, paired: false), target(1)], of: new).isEmpty)
    }

    @Test func aKnownBoardIsNotRestored() {
        let cache = SlotCache(storage: InMemoryStorage())
        _ = cache.save([target(0, name: "Mac")], of: old)
        _ = cache.save([target(0)], of: new)
        #expect(cache.save([target(0)], of: old).isEmpty)
    }

    @Test func aHuecoWithANameIsLeftAlone() {
        let cache = SlotCache(storage: InMemoryStorage())
        _ = cache.save([target(0, name: "Mac")], of: old)
        #expect(cache.save([target(0, name: "PC")], of: new).isEmpty)
    }
}
