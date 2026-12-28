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

    private let fast = TargetSwitch(confirmTimeout: .milliseconds(60), wakeTimeout: .milliseconds(60))
    private let slow = TargetSwitch(confirmTimeout: .seconds(30), wakeTimeout: .seconds(30))

    /// Until the switch reaches `phase`, which it shows while it waits for the board.
    private func reaches(_ phase: TargetSwitch.Phase, _ switcher: TargetSwitch) async throws -> Bool {
        try await waitUntil(deadline: .now + .seconds(5)) { switcher.phase == phase }
    }

    @Test func switchesWhenTheBoardConfirmsAConnectedTarget() async throws {
        let board = FakeBoard()
        let state = Box(TargetSwitch.Board(active: 0, connected: true))
        let run = Task { await slow.choose(2, link: board) { state.value } }
        #expect(try await reaches(.switching(2), slow))
        #expect(slow.isBusy && slow.pending == 2)
        state.value.active = 2
        await run.value
        #expect(slow.phase == .idle && !slow.isBusy)
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(2))])
    }

    @Test func aSleepingTargetIsWokenBeforeTheSwitchEnds() async throws {
        let state = Box(TargetSwitch.Board(active: 5, connected: false))
        let run = Task { await slow.choose(5, link: FakeBoard()) { state.value } }
        #expect(try await reaches(.waking(5), slow))
        #expect(slow.isBusy)
        state.value.connected = true
        await run.value
        #expect(slow.phase == .idle)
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

    @Test func aSecondChoiceWhileSwitchingIsIgnored() async throws {
        let board = FakeBoard()
        let state = Box(TargetSwitch.Board(active: 0, connected: true))
        let run = Task { await slow.choose(2, link: board) { state.value } }
        #expect(try await reaches(.switching(2), slow))
        await slow.choose(3, link: board) { state.value }
        state.value.active = 2
        await run.value
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(2))])
    }
}
