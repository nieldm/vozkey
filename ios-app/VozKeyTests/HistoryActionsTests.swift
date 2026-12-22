import Foundation
import Testing
@testable import VozKey

@MainActor
struct HistoryActionsTests {
    struct Offline: LocalizedError { var errorDescription: String? { "sin conexión" } }

    @Test func anActionIsDoneThenClears() async {
        let actions = HistoryActions(doneFor: .milliseconds(20))
        let started = await actions.run(.resend) {}
        #expect(started)
        #expect(actions.phase(.resend) == .done)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(actions.phase(.resend) == nil)
    }

    @Test func aFailureKeepsItsReason() async {
        let actions = HistoryActions()
        await actions.run(.repeatCommand) { throw Offline() }
        #expect(actions.phase(.repeatCommand) == .failed("sin conexión"))
        #expect(!actions.isBusy)
    }

    @Test func noSecondSendWhileOneRuns() async {
        let actions = HistoryActions()
        let first = Task { await actions.run(.resend) { try await Task.sleep(for: .milliseconds(60)) } }
        try? await Task.sleep(for: .milliseconds(15))
        #expect(actions.phase(.resend) == .running && actions.isBusy)
        var ran = false
        let second = await actions.run(.sendTo(2)) { ran = true }
        #expect(!second && !ran)
        #expect(await first.value)
    }

    @Test func sendsToTheActiveTargetAsIs() async throws {
        let board = FakeBoard()
        try await HistoryActions.send("hola", to: 1, active: 1, on: board)
        #expect(board.sent == [.text("hola")])
    }

    @Test func sendsToAnotherTargetAndComesBack() async throws {
        let board = FakeBoard()
        try await HistoryActions.send("hola", to: 2, active: 1, on: board)
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(2)), .text("hola"),
                               .command(VozKeyProtocol.setTarget(1))])
    }
}
