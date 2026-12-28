import Foundation
import Testing
@testable import VozKey

struct BoardStateTests {
    private typealias P = VozKeyProtocol

    private func record(id: UInt8, flags: UInt8, layout: UInt8, icon: String = "", name: String) -> Data {
        var i = Data(icon.utf8)
        i.append(Data(repeating: 0, count: 8 - i.count))
        var n = Data(name.utf8)
        n.append(Data(repeating: 0, count: 17 - n.count))
        return Data([id, flags, layout]) + i + n
    }

    @Test func parsesStatus() throws {
        let s = try P.Status(Data([3, 0xFE, 0b1000_0011, 87, 0b10_0101, 3, 9, 0]))
        #expect(s.version == 3)
        #expect(s.activeTarget == 0xFE)
        #expect(s.connectedMask == 0b1000_0011) // slots 0, 1 and 7
        #expect(s.usbConnected)
        #expect(try !P.Status(Data([3, 0, 0, 0xFF, 0, 0, 0, 0])).usbConnected)
        #expect(s.battery == 87)
        #expect(s.typing && !s.pairingOpen && s.physicalKeyboard)
        #expect(s.droppedChars == 3 && s.droppedChunks == 9)
        #expect(try P.Status(Data([1, 0, 0, 0xFF, 0, 0, 0, 0])).battery == nil)
    }

    @Test func statusRejectsWrongLength() {
        #expect(throws: P.ParseError.wrongLength(7)) { try P.Status(Data(repeating: 0, count: 7)) }
        #expect(throws: P.ParseError.wrongLength(9)) { try P.Status(Data(repeating: 0, count: 9)) }
    }

    @Test func parsesTargets() throws {
        var data = Data()
        data += record(id: 0, flags: 0b011, layout: 1, icon: "💻", name: "MacBook Ñ")
        data += record(id: 1, flags: 0b101, layout: 0, name: "")
        data += record(id: 2, flags: 0, layout: 1, name: "12345678901234567")
        data += record(id: 3, flags: 0b001, layout: 1, icon: "👍🏽", name: "PC")
        for id in UInt8(4)...7 { data += record(id: id, flags: 0, layout: 1, name: "") }
        data += record(id: 0xFE, flags: 0b010, layout: 0, name: "")
        let all = try P.Target.list(data)
        #expect(all.map(\.id) == [0, 1, 2, 3, 4, 5, 6, 7, 0xFE])
        #expect(all[7].label == "Hueco 8")
        let t = [all[0], all[1], all[2], all[3], all[8]]
        #expect(t[0].paired && t[0].connected && !t[0].chat && t[0].layout == .es && t[0].name == "MacBook Ñ")
        #expect(t[1].paired && !t[1].connected && t[1].chat && t[1].layout == .us && t[1].name == "")
        #expect(t[0].icon == "💻" && t[0].label == "💻 MacBook Ñ")
        #expect(t[1].icon == "" && t[1].label == "Hueco 2")
        #expect(t[2].name == "12345678901234567" && t[2].label == "12345678901234567")
        #expect(t[3].icon == "👍🏽" && t[3].label == "👍🏽 PC")
        #expect(t[4].label == "USB")
        #expect(t[4].isUSB && t[4].connected)
    }

    @Test func targetsRejectWrongLength() {
        #expect(throws: P.ParseError.wrongLength(100)) { try P.Target.list(Data(repeating: 0, count: 100)) }
        #expect(throws: P.ParseError.wrongLength(0)) { try P.Target.list(Data()) }
        #expect(throws: P.ParseError.wrongLength(280)) { try P.Target.list(Data(repeating: 0, count: 280)) }
        #expect(throws: P.ParseError.wrongLength(20)) { try P.Target(Data(repeating: 0, count: 20)) }
    }

    @Test func aNotificationWithSomeRecordsUpdatesOnlyThose() throws {
        var full = Data()
        for id in UInt8(0)...7 { full += record(id: id, flags: 0b001, layout: 1, name: "") }
        full += record(id: 0xFE, flags: 0, layout: 1, name: "")
        var targets = P.Target.merge(try P.Target.list(full), into: [])
        // The board splits 9 records over notifications that fit the MTU: here 6, then 3.
        let tail = record(id: 6, flags: 0b011, layout: 0, name: "Deck") + record(id: 7, flags: 0b001, layout: 1, name: "")
            + record(id: 0xFE, flags: 0b010, layout: 1, name: "")
        targets = P.Target.merge(try P.Target.list(tail), into: targets)
        #expect(targets.map(\.id) == [0, 1, 2, 3, 4, 5, 6, 7, 0xFE])
        #expect(targets[6].connected && targets[6].name == "Deck" && targets[6].layout == .us)
        #expect(!targets[0].connected && targets[8].connected)
    }

    @Test func slotsUpToSevenAreSingleTargets() {
        #expect(P.isSingleTarget(7) && P.isSingleTarget(P.usbTarget))
        #expect(!P.isSingleTarget(8) && !P.isSingleTarget(P.broadcastTarget))
    }

    @Test func commandBuilders() {
        #expect(P.setTarget(0xFF) == Data([0x02, 0xFF]))
        #expect(P.setTarget(2) == Data([0x02, 0x02]))
        #expect(P.setLayout(slot: 1, .us) == Data([0x03, 1, 0]))
        #expect(P.setLayout(slot: 0xFE, .es) == Data([0x03, 0xFE, 1]))
        #expect(P.setChatMode(slot: 3, true) == Data([0x04, 3, 1]))
        #expect(P.setChatMode(slot: 3, false) == Data([0x04, 3, 0]))
        #expect(P.pairNew(slot: 2) == Data([0x05, 2]))
        #expect(P.forget(slot: 0) == Data([0x06, 0]))
    }

    @Test func toleratesInvalidUTF8() throws {
        var d = Data([0, 1, 0, 0xFF, 0xFE]) + Data(repeating: 0, count: 6)
        d += Data([0x41, 0xC3]) + Data(repeating: 0, count: 15)
        let t = try P.Target(d)
        #expect(t.icon == "\u{FFFD}\u{FFFD}")
        #expect(t.name == "A\u{FFFD}")
    }

    @Test func setNameAndIcon() {
        #expect(P.setName(slot: 1, "PC") == Data([0x08, 1]) + Data("PC".utf8))
        #expect(P.setName(slot: 2, "") == Data([0x08, 2]))
        #expect(P.setIcon(slot: 0, "🎮") == Data([0x09, 0]) + Data("🎮".utf8))
        // 17 bytes max; "ñ" (2 bytes) at offset 16 must not be split.
        #expect(P.setName(slot: 0, String(repeating: "a", count: 16) + "ñ")
                == Data([0x08, 0]) + Data(String(repeating: "a", count: 16).utf8))
        #expect(P.setName(slot: 0, "Portátil de trabajo").count == 2 + 17)
        // Skin tone emoji is exactly 8 bytes and fits.
        #expect(P.setIcon(slot: 0, "👍🏽") == Data([0x09, 0]) + Data("👍🏽".utf8))
        // Third grapheme dropped whole.
        #expect(P.setIcon(slot: 0, "🎮🎧📺") == Data([0x09, 0]) + Data("🎮🎧".utf8))
        // ZWJ sequence over 8 bytes keeps leading scalars, without a trailing joiner.
        #expect(P.setIcon(slot: 0, "👨‍💻") == Data([0x09, 0]) + Data("👨".utf8))
        #expect(P.setIcon(slot: 0, "👩🏽‍💻") == Data([0x09, 0]) + Data("👩🏽".utf8))
        #expect(P.setIcon(slot: 0, "🖥️") == Data([0x09, 0]) + Data("🖥️".utf8))
        for s in ["👨‍👩‍👧‍👦", "🏳️‍🌈", "⌨️💻", "ñññññ"] {
            let payload = P.setIcon(slot: 0, s).dropFirst(2)
            #expect(payload.count <= 8)
            #expect(String(data: payload, encoding: .utf8) != nil)
        }
    }
}

struct ActiveTargetDisplayTests {
    private typealias P = VozKeyProtocol

    @Test func displays() throws {
        var rec = Data([1, 3, 1]) + Data("🎮".utf8) + Data(repeating: 0, count: 4)
        rec += Data("Xbox".utf8) + Data(repeating: 0, count: 13)
        let t = try P.Target(rec)
        let s = try P.Status(Data([2, 1, 0, 0xFF, 0, 0, 0, 0]))
        #expect(ActiveTargetDisplay(status: s, targets: [t]) == .init(icon: "🎮", name: "Xbox", symbol: "keyboard"))
        let b = try P.Status(Data([2, 0xFF, 0, 0xFF, 0, 0, 0, 0]))
        #expect(ActiveTargetDisplay(status: b, targets: [t]).name == "Todos")
        #expect(ActiveTargetDisplay(status: nil, targets: []).symbol == "keyboard")
    }

    @Test func activityTranscriptTail() {
        let long = String(repeating: "a", count: 300) + "fin"
        let tail = DictationActivity.tail(long)
        #expect(tail.count == DictationActivity.maxTranscript && tail.hasSuffix("fin") && tail.hasPrefix("…"))
        #expect(DictationActivity.tail("hola") == "hola")
    }

    @Test func parsesSleepAndPairingCountdown() throws {
        let s = try P.Status(Data([2, 0, 0, 50, 0b1010, 0, 0, 42]))
        #expect(s.asleep)
        #expect(s.pairingOpen)
        #expect(s.pairingSecondsLeft == 42)
        let awake = try P.Status(Data([2, 0, 0, 50, 0b0010, 0, 0, 0]))
        #expect(!awake.asleep)
        #expect(awake.pairingSecondsLeft == 0)
    }

    @Test func parsesWakeOnlyFlag() throws {
        var record = Data(repeating: 0, count: P.Target.recordLength)
        record[0] = 3
        record[1] = 0b1001
        let t = try P.Target(record)
        #expect(t.wakeOnly)
        #expect(t.paired)
        #expect(!t.connected)
        record[1] = 0b0111
        #expect(try !P.Target(record).wakeOnly)
    }

    @Test func parsesMandoOffFlag() throws {
        var record = Data(repeating: 0, count: P.Target.recordLength)
        record[1] = 0b1_0011
        #expect(try P.Target(record).mandoOff)
        record[1] = 0b0_1111
        #expect(try !P.Target(record).mandoOff)
    }

    @Test func wakeAndPairingCommands() {
        #expect(P.setWakeOnly(slot: 2, true) == Data([0x0A, 2, 1]))
        #expect(P.setWakeOnly(slot: 0, false) == Data([0x0A, 0, 0]))
        #expect(P.wake(slot: 3) == Data([0x0B, 3]))
        #expect(P.setMando(slot: 1, false) == Data([0x11, 1, 0]))
        #expect(P.setMando(slot: 1, true) == Data([0x11, 1, 1]))
        #expect(P.openPairing() == Data([0x0C]))
    }
}
