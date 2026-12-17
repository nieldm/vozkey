import Testing
import Foundation
@testable import VozKeyMac

struct HostFrameTests {
    @Test func ptt() {
        #expect(HostFrame.ptt(true) == Data([0x01, 1]))
        #expect(HostFrame.ptt(false) == Data([0x01, 0]))
    }

    @Test func focusIsCutOnACharacterBoundary() {
        let frame = HostFrame.focus(String(repeating: "ñ", count: 40))
        #expect(frame.first == 0x02)
        #expect(frame.count - 1 <= HostFrame.focusMax)
        #expect(String(data: frame.dropFirst(), encoding: .utf8) != nil)
    }
}

struct PTTModeTests {
    @Test func holdFollowsTheKey() {
        #expect(PTTMode.next(mode: .hold, talking: false, keyDown: true) == true)
        #expect(PTTMode.next(mode: .hold, talking: true, keyDown: false) == false)
        #expect(PTTMode.next(mode: .hold, talking: true, keyDown: true) == nil)
    }

    @Test func toggleFlipsOnPressOnly() {
        #expect(PTTMode.next(mode: .toggle, talking: false, keyDown: true) == true)
        #expect(PTTMode.next(mode: .toggle, talking: true, keyDown: true) == false)
        #expect(PTTMode.next(mode: .toggle, talking: true, keyDown: false) == nil)
    }
}

struct HostActionTests {
    @Test func parsesKindAndArgument() {
        #expect(HostAction(Data([0x01]) + Data("Safari".utf8)) == HostAction(Data([1, 0x53, 0x61, 0x66, 0x61, 0x72, 0x69])))
        let a = HostAction(Data([0x07]) + Data("AirPods".utf8))
        #expect(a?.kind == .audioOutput)
        #expect(a?.argument == "AirPods")
        #expect(HostAction(Data([0x08]))?.kind == .playPause)
        #expect(HostAction(Data([0x00])) == nil)
        #expect(HostAction(Data()) == nil)
    }
}
