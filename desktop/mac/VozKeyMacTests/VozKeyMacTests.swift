import Testing
import Foundation
import Carbon.HIToolbox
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

struct PTTShortcutTests {
    let ctrlOpt = UInt32(controlKey | optionKey)

    @Test func aTypingKeyNeedsCommandControlOrOption() {
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_ANSI_A), modifiers: 0) == .failure(.needsModifier))
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_Space), modifiers: UInt32(shiftKey)) == .failure(.needsModifier))
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_ANSI_A), modifiers: UInt32(cmdKey))
            == .success(.keyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey))))
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_Space), modifiers: ctrlOpt) == .success(.standard))
    }

    @Test func functionAndNonTypingKeysWorkAlone() {
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_F13), modifiers: 0) == .success(.keyCombo(keyCode: UInt32(kVK_F13), modifiers: 0)))
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_F20), modifiers: 0) == .success(.keyCombo(keyCode: UInt32(kVK_F20), modifiers: 0)))
        #expect(PTTShortcut.combo(keyCode: UInt16(kVK_Home), modifiers: 0) == .success(.keyCombo(keyCode: UInt32(kVK_Home), modifiers: 0)))
    }

    @Test func labels() {
        #expect(PTTShortcut.standard.label == "⌃⌥Espacio")
        #expect(PTTShortcut.keyCombo(keyCode: UInt32(kVK_F5), modifiers: UInt32(optionKey | cmdKey | shiftKey)).label == "⌥⇧⌘F5")
        #expect(PTTShortcut.modifier(keyCode: UInt16(kVK_RightOption)).label == "⌥ derecho")
        #expect(PTTShortcut.modifier(keyCode: UInt16(kVK_Command)).label == "⌘ izquierdo")
    }

    @Test func aPresetSavedByTheOldPickerStillLoads() throws {
        let old = Data(#"{"keyCode":50,"modifiers":2048,"label":"⌥º"}"#.utf8)
        #expect(try JSONDecoder().decode(PTTShortcut.self, from: old) == .keyCombo(keyCode: 50, modifiers: 2048))
    }

    @Test func roundTrips() throws {
        for shortcut in [PTTShortcut.standard, .modifier(keyCode: UInt16(kVK_RightOption))] {
            let data = try JSONEncoder().encode(shortcut)
            #expect(try JSONDecoder().decode(PTTShortcut.self, from: data) == shortcut)
        }
    }

    @Test func modifierSideFollowsItsDeviceBit() {
        #expect(PTTShortcut.Side.isDown(UInt16(kVK_RightOption), flags: 0x80040))
        #expect(!PTTShortcut.Side.isDown(UInt16(kVK_RightOption), flags: 0x80020))
    }
}

struct ShortcutRecordingTests {
    @Test func aKeyWithModifiersIsRecorded() {
        var r = ShortcutRecording()
        #expect(r.modifier(UInt16(kVK_Control), down: true) == nil)
        #expect(r.modifier(UInt16(kVK_Option), down: true) == nil)
        #expect(r.keyDown(UInt16(kVK_Space), modifiers: UInt32(controlKey | optionKey)) == .recorded(.standard))
    }

    @Test func aLoneModifierPressedAndReleasedIsRecorded() {
        var r = ShortcutRecording()
        #expect(r.modifier(UInt16(kVK_RightOption), down: true) == nil)
        #expect(r.modifier(UInt16(kVK_RightOption), down: false) == .recorded(.modifier(keyCode: UInt16(kVK_RightOption))))
    }

    @Test func twoModifiersAreNotALoneModifier() {
        var r = ShortcutRecording()
        _ = r.modifier(UInt16(kVK_RightOption), down: true)
        _ = r.modifier(UInt16(kVK_Command), down: true)
        #expect(r.modifier(UInt16(kVK_Command), down: false) == nil)
        #expect(r.modifier(UInt16(kVK_RightOption), down: false) == nil)
    }

    @Test func escCancelsAndATypingKeyIsRejected() {
        var r = ShortcutRecording()
        #expect(r.keyDown(UInt16(kVK_Escape), modifiers: 0) == .cancelled)
        #expect(r.keyDown(UInt16(kVK_ANSI_A), modifiers: 0) == .rejected(.needsModifier))
    }
}

struct ModifierPressTests {
    func run(_ events: [ModifierPress.Event], _ mode: PTTMode.Kind) -> [ModifierPress.Output] {
        var press = ModifierPress()
        return events.compactMap { press.handle($0, mode: mode) }
    }

    @Test func holdStartsAfterTheDelayAndStopsOnRelease() {
        #expect(run([.modifierDown, .timerFired, .modifierUp], .hold) == [.start, .stop])
    }

    @Test func aQuickTapInHoldModeDictatesNothing() {
        #expect(run([.modifierDown, .modifierUp, .timerFired], .hold) == [])
    }

    @Test func anotherKeyBeforeTheStartDictatesNothing() {
        #expect(run([.modifierDown, .otherKey, .timerFired, .modifierUp], .hold) == [])
    }

    @Test func anotherKeyAfterTheStartStops() {
        #expect(run([.modifierDown, .timerFired, .otherKey, .modifierUp], .hold) == [.start, .stop])
    }

    @Test func toggleCountsOnRelease() {
        #expect(run([.modifierDown, .modifierUp, .modifierDown, .timerFired, .modifierUp], .toggle) == [.toggle, .toggle])
    }

    @Test func toggleIgnoresAPressWithAnotherKey() {
        #expect(run([.modifierDown, .otherKey, .modifierUp], .toggle) == [])
    }
}

struct ClientFrameTests {
    @Test func roundTrip() {
        var reader = ClientFrame.Reader()
        let frame = ClientFrame.encode(HostFrame.ptt(true))
        #expect(frame == Data([0x56, 2, 0x01, 1]))
        let payloads = frame.compactMap { reader.feed($0) }
        #expect(payloads == [HostFrame.ptt(true)])
    }

    @Test func skipsNoiseAndBadLengths() {
        var reader = ClientFrame.Reader()
        let bytes: [UInt8] = [0x00, 0x56, 0xFF, 0x13, 0x56, 0x00, 0x56, 0x02, 0x08, 0x41]
        let payloads = bytes.compactMap { reader.feed($0) }
        #expect(payloads == [Data([0x08, 0x41])])
    }

    @Test func refusesEmptyAndTooLong() {
        #expect(ClientFrame.encode(Data()).isEmpty)
        #expect(ClientFrame.encode(Data(count: ClientFrame.payloadMax + 1)).isEmpty)
        #expect(ClientFrame.encode(Data(count: ClientFrame.payloadMax)).count == ClientFrame.payloadMax + 2)
    }
}

struct ActionDedupTests {
    let play = HostAction(Data([8]))!
    let next = HostAction(Data([9]))!

    @Test func sameActionOnBothChannelsRunsOnce() {
        var dedup = ActionDedup()
        let t = Date()
        let runs = [dedup.isNew(play, at: t), dedup.isNew(play, at: t + 0.1), dedup.isNew(next, at: t + 0.2)]
        #expect(runs == [true, false, true])
    }

    @Test func pressingAgainLaterRunsAgain() {
        var dedup = ActionDedup()
        let t = Date()
        let runs = [dedup.isNew(play, at: t), dedup.isNew(play, at: t + 1)]
        #expect(runs == [true, true])
    }
}

struct OpenAppNameTests {
    @Test func exactNameWinsThenContains() {
        #expect(OpenApps.matchIndex("herdr", in: ["Herdr Helper", "Herdr"]) == 1)
        #expect(OpenApps.matchIndex("chrome", in: ["Safari", "Google Chrome"]) == 1)
        #expect(OpenApps.matchIndex("Herdr", in: ["Safari"]) == nil)
        #expect(OpenApps.matchIndex(" ", in: ["Safari"]) == nil)
    }
}
