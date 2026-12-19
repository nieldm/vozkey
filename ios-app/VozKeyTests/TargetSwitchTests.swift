import Foundation
import Testing
@testable import VozKey

@MainActor
struct TargetSwitchTests {
    private final class Failing: BoardSender {
        struct Offline: LocalizedError { var errorDescription: String? { "sin conexión" } }
        func send(text: String) async throws { throw Offline() }
        func send(key: VozKeyProtocol.SpecialKey) async throws { throw Offline() }
        func send(command data: Data) async throws { throw Offline() }
        func sendLatest(command data: Data) {}
    }

    private let fast = TargetSwitch(confirmTimeout: .milliseconds(60), wakeTimeout: .milliseconds(60),
                                    poll: .milliseconds(5))

    @Test func switchesWhenTheBoardConfirmsAConnectedTarget() async {
        let board = FakeBoard()
        var state = TargetSwitch.Board(active: 0, connected: true)
        let run = Task { await fast.choose(2, link: board) { state } }
        try? await Task.sleep(for: .milliseconds(15))
        #expect(fast.phase == .switching(2) && fast.isBusy && fast.pending == 2)
        state.active = 2
        await run.value
        #expect(fast.phase == .idle && !fast.isBusy)
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(2))])
    }

    @Test func aSleepingTargetIsWokenBeforeTheSwitchEnds() async {
        var state = TargetSwitch.Board(active: 5, connected: false)
        let run = Task { await fast.choose(5, link: FakeBoard()) { state } }
        try? await Task.sleep(for: .milliseconds(15))
        #expect(fast.phase == .waking(5) && fast.isBusy)
        state.connected = true
        await run.value
        #expect(fast.phase == .idle)
    }

    @Test func aTargetThatNeverConnectsDidNotWake() async {
        await fast.choose(5, link: FakeBoard()) { .init(active: 5, connected: false) }
        #expect(fast.phase == .didNotWake(5))
    }

    @Test func noConfirmationFromTheBoardIsNoAnswer() async {
        await fast.choose(1, link: FakeBoard()) { .init(active: 0, connected: true) }
        #expect(fast.phase == .noAnswer)
    }

    @Test func aFailedWriteSaysWhy() async {
        await fast.choose(1, link: Failing()) { .init(active: 0, connected: true) }
        #expect(fast.phase == .failed("sin conexión"))
    }

    @Test func broadcastNeedsNoWaking() async {
        await fast.choose(VozKeyProtocol.broadcastTarget, link: FakeBoard()) {
            .init(active: VozKeyProtocol.broadcastTarget, connected: nil)
        }
        #expect(fast.phase == .idle)
    }

    @Test func aSecondChoiceWhileSwitchingIsIgnored() async {
        let board = FakeBoard()
        var state = TargetSwitch.Board(active: 0, connected: true)
        let run = Task { await fast.choose(2, link: board) { state } }
        try? await Task.sleep(for: .milliseconds(15))
        await fast.choose(3, link: board) { state }
        state.active = 2
        await run.value
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(2))])
    }
}
