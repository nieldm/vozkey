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

struct DataFrameTests {
    @Test func chunksWithIndexAndLastBit() {
        let frames = DataFrames.frames(Data(repeating: 7, count: 250))
        #expect(frames.count == 3)
        #expect(frames.map { $0[1] } == [0x00, 0x01, 0x82])
        #expect(frames.map { $0.count } == [122, 122, 12])
        #expect(frames.allSatisfy { $0[0] == 0x03 })
    }

    @Test func emptyMessageIsOneLastChunk() {
        #expect(DataFrames.frames(Data()) == [Data([0x03, 0x80])])
    }

    @Test func tooLongIsDropped() {
        #expect(DataFrames.frames(Data(count: 120 * 129)).isEmpty)
    }
}

struct FocusWindowTests {
    @Test func theTitleWinsOverAShiftedIndex() {
        #expect(OpenApps.pick(["A", "B", "C"], index: 0, title: "C", cut: false) == 2)
    }

    @Test func aRepeatedTitleKeepsTheIndex() {
        #expect(OpenApps.pick(["zsh", "zsh", "zsh"], index: 2, title: "zsh", cut: false) == 2)
    }

    @Test func aSavedButtonMatchesByTitleOnly() {
        #expect(OpenApps.pick(["A", "B"], index: -1, title: "B", cut: false) == 1)
        #expect(OpenApps.pick(["A", "B"], index: -1, title: "Gone", cut: false) == nil)
    }

    @Test func theIndexHoldsWhenTheTitleChanged() {
        #expect(OpenApps.pick(["A", "B"], index: 1, title: "Renamed", cut: false) == 1)
    }

    @Test func aCutTitleMatchesItsStart() {
        #expect(OpenApps.pick(["Short", "A long window title"], index: -1, title: "A long", cut: true) == 1)
        #expect(OpenApps.pick(["A long window title"], index: -1, title: "A long", cut: false) == nil)
    }
}
