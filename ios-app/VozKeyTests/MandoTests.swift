import Foundation
import Testing
@testable import VozKey

struct MandoTests {
    @Test func mandoGoesToOneComputerWithTheMandoOn() throws {
        var deck = VozKeyProtocol.Target(id: 1, connected: true, icon: "🎮", name: "Deck")
        let mac = VozKeyProtocol.Target(id: 0, connected: true, icon: "🍎", name: "Mac")
        #expect(try VozKeyProtocol.mandoSlot(active: 1, targets: [mac, deck]) == 1)
        deck.mandoOff = true
        #expect(throws: MandoError.mandoOff) { try VozKeyProtocol.mandoSlot(active: 1, targets: [mac, deck]) }
        #expect(try VozKeyProtocol.mandoSlot(active: 0, targets: [mac, deck]) == 0)
        #expect(throws: MandoError.noComputer) {
            try VozKeyProtocol.mandoSlot(active: VozKeyProtocol.broadcastTarget, targets: [mac, deck])
        }
        #expect(throws: MandoError.noComputer) { try VozKeyProtocol.mandoSlot(active: nil, targets: []) }
    }

    @Test func nothingHeldIsTheNeutralReport() {
        #expect([UInt8](VozKeyProtocol.mando(slot: 2, held: [])) == [0x0F, 2, 0, 0, 8, 0x80, 0x80, 0, 0, 0x80, 0x80])
    }

    @Test func buttonsSetTheirBitsLittleEndian() {
        let data = [UInt8](VozKeyProtocol.mando(slot: 0, held: [.a, .start, .guide]))
        #expect(data[2] == 0x01 && data[3] == 0x12)
    }

    @Test func crossArmsMakeTheHat() {
        func hat(_ held: Set<MandoButton>) -> UInt8 { [UInt8](VozKeyProtocol.mando(slot: 0, held: held))[4] }
        #expect(hat([.up]) == 0)
        #expect(hat([.up, .right]) == 1)
        #expect(hat([.down]) == 4)
        #expect(hat([.left, .up]) == 7)
        #expect(hat([.up, .down]) == 8)
    }

    @Test func oldButtonsStillDecodeAndMandoButtonsRoundTrip() throws {
        let button = PadButton(title: "Saltar", symbol: "gamecontroller", action: .mando(.a))
        let data = try JSONEncoder().encode(button)
        #expect(try JSONDecoder().decode(PadButton.self, from: data) == button)
        #expect(button.isMando)
    }

    @Test func sticksAndTriggersFillTheAxes() {
        var state = MandoState()
        state.left = .init(x: -1, y: 1)
        state.right = .init(x: 0.5, y: 0)
        state.leftTrigger = 1
        state.rightTrigger = 0.5
        let data = [UInt8](VozKeyProtocol.mando(slot: 0, state: state))
        #expect(Array(data[5...]) == [0, 255, 255, 128, 191, 128])
        state.left = .init(x: 3, y: -3) // past the edge is the edge
        #expect(Array([UInt8](VozKeyProtocol.mando(slot: 0, state: state))[5...6]) == [255, 0])
    }

    @MainActor @Test func movingAStickSendsAndCentringStopsRepeating() async throws {
        let board = FakeBoard()
        let runner = MandoRunner(repeatInterval: .milliseconds(20))
        runner.update(slot: 2, link: board) { $0.left = .init(x: 1, y: 0) }
        runner.update(slot: 2, link: board) { $0.left = .init(x: 1, y: 0) } // unchanged: nothing sent
        runner.update(slot: 2, link: board) { $0.left = .init() }
        let count = board.sent.count
        try await Task.sleep(for: .milliseconds(80))
        #expect(board.sent.count == count)
        #expect(board.sent.last == .command(VozKeyProtocol.mando(slot: 2, held: [])))
    }

    @MainActor @Test func runnerSendsPressAndRelease() async {
        let board = FakeBoard()
        let runner = MandoRunner(repeatInterval: .seconds(60))
        runner.press(.a, slot: 1, link: board)
        runner.press(.up, slot: 1, link: board)
        runner.release(.a, link: board)
        runner.releaseAll(link: board)
        #expect(board.sent == [
            .command(VozKeyProtocol.mando(slot: 1, held: [.a])),
            .command(VozKeyProtocol.mando(slot: 1, held: [.a, .up])),
            .command(VozKeyProtocol.mando(slot: 1, held: [.up])),
            .command(VozKeyProtocol.mando(slot: 1, held: [])),
        ])
        #expect(runner.held.isEmpty)
    }

    @MainActor @Test func runnerRepeatsWhileHeld() async throws {
        let board = FakeBoard()
        let runner = MandoRunner(repeatInterval: .milliseconds(20))
        runner.press(.b, slot: 0, link: board)
        try await Task.sleep(for: .milliseconds(120))
        runner.releaseAll(link: board)
        let count = board.sent.count
        #expect(count >= 3)
        try await Task.sleep(for: .milliseconds(80))
        #expect(board.sent.count == count)
    }

    @MainActor @Test func releaseAllWithNothingHeldSendsNothing() async {
        let board = FakeBoard()
        MandoRunner(repeatInterval: .seconds(60)).releaseAll(link: board)
        #expect(board.sent.isEmpty)
    }

    @Test func mandoShortcutTapsTheButtonOnTheActiveSlot() async throws {
        let board = FakeBoard()
        let runner = CommandRunner(link: board, board: { (1, [try! CommandRunnerTests.target(1)]) }, stopDictation: { "" },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "MandoTests-\(UUID()).jsonl")),
                                   polish: { $0 })
        var reload = Shortcut(phrase: "recarga", steps: [])
        reload.mando = .x
        try await runner.press(reload, text: "")
        #expect(board.sent == [.command(VozKeyProtocol.mando(slot: 1, held: [.x])),
                               .command(VozKeyProtocol.mando(slot: 1, held: []))])
        #expect(reload.summary == "Mando: X")
    }

    @Test func mandoShortcutNeedsOneComputer() async throws {
        let board = FakeBoard()
        let runner = CommandRunner(link: board, board: { (VozKeyProtocol.broadcastTarget, []) }, stopDictation: { "" },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "MandoTests-\(UUID()).jsonl")),
                                   polish: { $0 })
        var reload = Shortcut(phrase: "recarga", steps: [])
        reload.mando = .x
        await #expect(throws: MandoError.noComputer) { try await runner.press(reload, text: "") }
        #expect(board.sent.isEmpty)
    }

    @Test func shortcutsSavedBeforeMandoStillLoad() {
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","phrase":"copiar","steps":[{"modifiers":8,"key":6}],"variants":[]}]"#
        let storage = InMemoryStorage()
        storage.set(Data(old.utf8), forKey: "VozKeyShortcuts.v2")
        #expect(ShortcutStore(storage: storage).items.first?.mando == nil)
    }

    @Test func mandoShortcutWorksOnUSB() async throws {
        let board = FakeBoard()
        let runner = CommandRunner(link: board, board: { (VozKeyProtocol.usbTarget, []) }, stopDictation: { "" },
                                   history: HistoryStore(file: .temporaryDirectory.appending(path: "MandoTests-\(UUID()).jsonl")),
                                   polish: { $0 })
        var jump = Shortcut(phrase: "salta", steps: [])
        jump.mando = .a
        try await runner.press(jump, text: "")
        #expect(board.sent.first == .command(VozKeyProtocol.mando(slot: 0xFE, held: [.a])))
    }

    @MainActor @Test func sweepSendsEveryInputAndEndsNeutral() async {
        let board = FakeBoard()
        let runner = MandoRunner(repeatInterval: .seconds(60))
        let steps = MandoSweep.steps.map { MandoSweep.Step(state: $0.state, hold: .zero) }
        await runner.sweep(slot: 0xFE, link: board, steps: steps)
        let reports: [[UInt8]] = board.sent.compactMap {
            if case .command(let data) = $0 { [UInt8](data) } else { nil }
        }
        let buttons = reports.reduce(UInt16(0)) { $0 | UInt16($1[2]) | UInt16($1[3]) << 8 }
        #expect(buttons == 0x1FFF) // all 13 buttons
        #expect(Set(reports.map { $0[4] }) == Set(0...8)) // the 8 cross directions and centred
        for axis in [5, 6, 9, 10] { // both sticks reach both ends
            #expect(reports.contains { $0[axis] == 0 } && reports.contains { $0[axis] == 255 })
        }
        for trigger in [7, 8] {
            #expect(reports.contains { $0[trigger] == 255 })
        }
        #expect(reports.allSatisfy { $0[1] == 0xFE })
        #expect(board.sent.last == .command(VozKeyProtocol.mando(slot: 0xFE, held: [])))
        #expect(runner.held.isEmpty)
    }
}
