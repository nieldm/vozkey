import Foundation
import Testing
@testable import VozKey

struct BoardStateTests {
    private typealias P = VozKeyProtocol

    private func record(id: UInt8, flags: UInt8, layout: UInt8, name: String) -> Data {
        var d = Data([id, flags, layout]) + Data(name.utf8)
        d.append(Data(repeating: 0, count: 20 - d.count))
        return d
    }

    @Test func parsesStatus() throws {
        let s = try P.Status(Data([1, 0xFE, 0b10011, 87, 0b101, 3, 9, 0]))
        #expect(s.version == 1)
        #expect(s.activeTarget == 0xFE)
        #expect(s.connectedMask == 0b10011)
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
        data += record(id: 0, flags: 0b011, layout: 1, name: "MacBook Ñ")
        data += record(id: 1, flags: 0b101, layout: 0, name: "")
        data += record(id: 2, flags: 0, layout: 1, name: "12345678901234567")
        data += record(id: 3, flags: 0b001, layout: 1, name: "PC")
        data += record(id: 0xFE, flags: 0b010, layout: 0, name: "")
        let t = try P.Target.list(data)
        #expect(t.map(\.id) == [0, 1, 2, 3, 0xFE])
        #expect(t[0].paired && t[0].connected && !t[0].chat && t[0].layout == .es && t[0].name == "MacBook Ñ")
        #expect(t[1].paired && !t[1].connected && t[1].chat && t[1].layout == .us && t[1].name == "")
        #expect(t[2].name == "12345678901234567")
        #expect(t[4].isUSB && t[4].connected)
    }

    @Test func targetsRejectWrongLength() {
        #expect(throws: P.ParseError.wrongLength(80)) { try P.Target.list(Data(repeating: 0, count: 80)) }
        #expect(throws: P.ParseError.wrongLength(101)) { try P.Target.list(Data(repeating: 0, count: 101)) }
        #expect(throws: P.ParseError.wrongLength(19)) { try P.Target(Data(repeating: 0, count: 19)) }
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
}
