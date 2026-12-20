import Foundation
import Testing
@testable import VozKey

struct SimulatedBoardTests {
    typealias P = VozKeyProtocol
    let start = Date(timeIntervalSince1970: 1_000)

    @Test func startsOnMacWithSampleSlots() {
        let board = SimulatedBoard()
        #expect(board.status.activeTarget == 0)
        #expect(board.targets.map(\.title) == ["Mac", "PC", "Portátil", "USB"])
        #expect(board.status.connectedMask == 0b011)
        #expect(board.status.usbConnected)
    }

    @Test func setTargetChangesTheActiveOneAndWakesASleepingSlot() {
        var board = SimulatedBoard()
        board.receive(P.setTarget(2))
        #expect(board.status.activeTarget == 2)
        #expect(board.status.connectedMask == 0b111)
        #expect(board.log.map(\.summary) == ["→ Portátil"])
    }

    @Test func unknownSlotDoesNotChangeTheActiveOne() {
        var board = SimulatedBoard()
        board.receive(P.setTarget(6))
        #expect(board.status.activeTarget == 0)
    }

    @Test func textIsNotedWhereItLandsWithItsChunks() throws {
        var board = SimulatedBoard()
        board.receive(P.setTarget(1), at: start)
        try board.receive(text: "hola", chatMaxChars: nil, at: start.addingTimeInterval(0.12))
        let text = try #require(board.log.last)
        #expect(text.kind == "TEXT")
        #expect(text.summary == "«hola»")
        #expect(text.active == 1)
        #expect(text.writes == [Data([0x01, 0x80]) + Data("hola".utf8)])
        try board.receive(text: String(repeating: "a", count: 300), chatMaxChars: nil)
        #expect(board.log.last?.summary.hasSuffix("(2 trozos)") == true)
    }

    @Test func decodesKeysCombosAndActions() {
        var board = SimulatedBoard()
        board.receive(P.key(.enter))
        board.receive(P.keyCombo(target: P.broadcastTarget, [KeyCombo(modifiers: KeyCombo.gui, key: 0x14)]))
        board.receive(P.hostAction(target: 0, HostAction(kind: .openApp, argument: "Safari")))
        #expect(board.log.map(\.kind) == ["KEY", "KEY_COMBO", "HOST_ACTION"])
        #expect(board.log[0].summary == "enter")
        #expect(board.log[1].summary.hasPrefix("Todos: "))
        #expect(board.log[2].summary == "Mac: Abrir app «Safari»")
    }

    @Test func refreshAnswersWithSampleAppsAtOnce() {
        var board = SimulatedBoard()
        #expect(board.receive(P.hostAction(target: 1, HostAction(kind: .refresh))).keys.sorted() == [1])
        let all = board.receive(P.hostAction(target: P.broadcastTarget, HostAction(kind: .refresh)))
        #expect(all.keys.sorted() == [0, 1])
        #expect(all[0]?.apps.first?.name == "Safari")
    }

    @Test func directedMessageLeavesTheActiveOne() async throws {
        // «Dile a PC, hola» with Mac active, as CommandRunner sends it.
        var board = SimulatedBoard()
        board.receive(P.setTarget(1))
        try board.receive(text: "hola", chatMaxChars: nil)
        board.receive(P.setTarget(0))
        #expect(board.log.map(\.kind) == ["SET_TARGET", "TEXT", "SET_TARGET"])
        #expect(board.log[1].active == 1)
        #expect(board.status.activeTarget == 0)
    }

    @Test func clearEmptiesTheLog() {
        var board = SimulatedBoard()
        board.receive(P.key(.escape))
        board.clear()
        #expect(board.log.isEmpty)
        #expect(board.transcript.isEmpty)
    }
}
