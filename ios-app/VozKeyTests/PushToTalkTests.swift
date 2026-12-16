import Foundation
import Testing
@testable import VozKey

struct PushToTalkTests {
    private func status(mask: UInt8 = 0, flags: UInt8 = 0) -> Data { Data([2, 0, mask, 90, flags, 0, 0, 0]) }

    @Test func firstReadNeverTriggers() {
        #expect(PTTTrigger.action(old: nil, new: status(flags: 0x10)) == .none)
    }

    @Test func pttBitEdges() {
        #expect(PTTTrigger.action(old: status(), new: status(flags: 0x11)) == .start)
        #expect(PTTTrigger.action(old: status(flags: 0x10), new: status(flags: 0x11)) == .none)
        #expect(PTTTrigger.action(old: status(flags: 0x10), new: status()) == .stop)
        #expect(PTTTrigger.action(old: status(), new: status(mask: 1)) == .none)
    }
}
