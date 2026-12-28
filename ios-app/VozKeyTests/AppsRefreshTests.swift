import Foundation
import Testing
@testable import VozKey

@MainActor
struct AppsRefreshTests {
    private final class Failing: BoardSender {
        struct Offline: LocalizedError { var errorDescription: String? { "sin conexión" } }
        func send(text: String) async throws { throw Offline() }
        func send(key: VozKeyProtocol.SpecialKey) async throws { throw Offline() }
        func send(command data: Data) async throws { throw Offline() }
        func sendLatest(command data: Data) {}
    }

    private let fast = AppsRefresh(timeout: .milliseconds(60))
    private let asked = Date(timeIntervalSince1970: 1000)

    @Test func asksTheClientsAndEndsUpdatedWhenAListArrives() async throws {
        let board = FakeBoard(), slow = AppsRefresh(timeout: .seconds(30))
        let arrivals = Box(AppsRefresh.Arrivals())
        let refresh = Task { await slow.refresh(link: board, ready: true, arrivals: { arrivals.value }, now: { asked }) }
        #expect(try await waitUntil(deadline: .now + .seconds(5)) { slow.phase == .updating })
        arrivals.value.received = asked.addingTimeInterval(1)
        await refresh.value
        #expect(slow.phase == .updated)
        #expect(board.sent == [.command(VozKeyProtocol.hostAction(target: VozKeyProtocol.broadcastTarget,
                                                                  HostAction(kind: .refresh)))])
    }

    @Test func aListFromBeforeTheRequestIsNoAnswer() async {
        let old = AppsRefresh.Arrivals(received: asked.addingTimeInterval(-60))
        await fast.refresh(link: FakeBoard(), ready: true, arrivals: { old }, now: { asked })
        #expect(fast.phase == .noAnswer)
    }

    @Test func aBrokenListAndNothingElseIsIncomplete() async {
        let broken = AppsRefresh.Arrivals(broken: asked.addingTimeInterval(1))
        await fast.refresh(link: FakeBoard(), ready: true, arrivals: { broken }, now: { asked })
        #expect(fast.phase == .incomplete)
    }

    @Test func withoutTheBoardNothingIsSent() async {
        let board = FakeBoard()
        await fast.refresh(link: board, ready: false, arrivals: { .init() })
        #expect(fast.phase == .boardOff)
        #expect(board.sent.isEmpty)
    }

    @Test func aFailedWriteSaysWhy() async {
        await fast.refresh(link: Failing(), ready: true, arrivals: { .init() })
        #expect(fast.phase == .failed("sin conexión"))
    }
}

struct UpdatedAgoTests {
    @Test func countsWholeMinutesThenHours() {
        let at = Date(timeIntervalSince1970: 0)
        func ago(_ seconds: TimeInterval) -> String { AppsRefresh.updatedAgo(at, now: at.addingTimeInterval(seconds)) }
        #expect(ago(0) == "Actualizada hace menos de un minuto")
        #expect(ago(59) == "Actualizada hace menos de un minuto")
        #expect(ago(60) == "Actualizada hace 1 minuto")
        #expect(ago(150) == "Actualizada hace 2 minutos")
        #expect(ago(3600) == "Actualizada hace 1 hora")
        #expect(ago(3 * 3600 + 5) == "Actualizada hace 3 horas")
    }
}

struct DataAssemblerDropTests {
    @Test func aGapMarksTheSlotDroppedUntilTheNextChunk() {
        var a = DataAssembler()
        _ = a.feed(Data([1, 0x00, 0x41]))
        #expect(a.feed(Data([1, 0x02, 0x42])) == nil)
        #expect(a.dropped == 1)
        _ = a.feed(Data([1, 0x80, 0x43]))
        #expect(a.dropped == nil)
    }
}
