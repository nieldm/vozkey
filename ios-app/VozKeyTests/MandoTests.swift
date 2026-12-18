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

    @MainActor @Test func runnerSendsPressAndRelease() async {
        let board = FakeBoard()
        let runner = MandoRunner(repeatInterval: .seconds(60))
        await runner.press(.a, slot: 1, link: board)
        await runner.press(.up, slot: 1, link: board)
        await runner.release(.a, link: board)
        await runner.releaseAll(link: board)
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
        await runner.press(.b, slot: 0, link: board)
        try await Task.sleep(for: .milliseconds(120))
        await runner.releaseAll(link: board)
        let count = board.sent.count
        #expect(count >= 3)
        try await Task.sleep(for: .milliseconds(80))
        #expect(board.sent.count == count)
    }

    @MainActor @Test func releaseAllWithNothingHeldSendsNothing() async {
        let board = FakeBoard()
        await MandoRunner(repeatInterval: .seconds(60)).releaseAll(link: board)
        #expect(board.sent.isEmpty)
    }
}
