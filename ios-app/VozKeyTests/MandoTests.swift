import Foundation
import Testing
@testable import VozKey

struct MandoTests {
    @Test func nothingHeldIsTheNeutralReport() {
        #expect([UInt8](VozKeyProtocol.mando(slot: 2, held: [])) == [0x0F, 2, 0, 0, 8, 0x80, 0x80, 0x80, 0x80, 0, 0])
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
        #expect(Array(data[5...]) == [0, 255, 191, 128, 255, 128])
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
}
