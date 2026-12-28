import Foundation
import Observation
import Testing
@testable import VozKey

/// Observable state for a test to change while something waits on it.
@Observable
final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

/// How many times a condition was checked; not observed, so counting never wakes a wait.
final class Checks {
    var count = 0
    /// Until the waiter has checked once and sleeps on what it read.
    func started() async { while count == 0 { await Task.yield() } }
}

@MainActor
struct WaitUntilTests {
    struct Disconnected: Error {}

    private let later = ContinuousClock.now + .seconds(30)

    @Test func aConditionThatHoldsReturnsAtOnce() async throws {
        #expect(try await waitUntil(deadline: later) { true })
    }

    @Test func theChangeWakesItAndItChecksOnceMore() async throws {
        let typed = Box(false), checks = Checks()
        let waiter = Task { try await waitUntil(deadline: later) { checks.count += 1; return typed.value } }
        await checks.started()
        typed.value = true
        #expect(try await waiter.value)
        #expect(checks.count == 2)
    }

    @Test func aChangeThatDoesNotSatisfyItKeepsWaiting() async throws {
        let count = Box(0), checks = Checks()
        let waiter = Task { try await waitUntil(deadline: later) { checks.count += 1; return count.value >= 2 } }
        await checks.started()
        count.value = 1
        while checks.count < 2 { await Task.yield() }
        count.value = 2
        #expect(try await waiter.value)
        #expect(checks.count == 3)
    }

    @Test func aDisconnectEndsItWithTheConditionsError() async throws {
        let ready = Box(true), typed = Box(false), checks = Checks()
        let waiter = Task {
            try await waitUntil(deadline: later) {
                checks.count += 1
                guard ready.value else { throw Disconnected() }
                return typed.value
            }
        }
        await checks.started()
        ready.value = false
        await #expect(throws: Disconnected.self) { try await waiter.value }
    }

    @Test func theDeadlineEndsItWithFalse() async throws {
        let typed = Box(false)
        #expect(try await waitUntil(deadline: .now + .milliseconds(20)) { typed.value } == false)
    }

    @Test func aPastDeadlineStillChecksOnce() async throws {
        #expect(try await waitUntil(deadline: .now - .seconds(1)) { true })
    }

    @Test func cancellingItsTaskEndsIt() async throws {
        let typed = Box(false), checks = Checks()
        let waiter = Task { try await waitUntil(deadline: later) { checks.count += 1; return typed.value } }
        await checks.started()
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
    }
}
