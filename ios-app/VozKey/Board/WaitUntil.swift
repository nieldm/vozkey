import Foundation
import Observation

/// Waits for a condition over `@Observable` state without polling: checks `condition`, and checks
/// it again each time a property it read changes, until it holds or `deadline` passes.
/// - Returns: true once `condition` holds; false when the deadline comes first.
/// - Throws: what `condition` throws (`BoardLinkError.notConnected`, say), or `CancellationError` when
///   its task is cancelled.
func waitUntil(deadline: ContinuousClock.Instant, _ condition: () throws -> Bool) async throws -> Bool {
    let wake = Wake()
    let timer = Task {
        guard (try? await Task.sleep(until: deadline, clock: .continuous)) != nil else { return }
        wake.expired = true
        wake.ring()
    }
    defer { timer.cancel() }
    while true {
        try Task.checkCancellation()
        let holds = try withObservationTracking { Result { try condition() } } onChange: {
            Task { @MainActor in wake.ring() }
        }.get()
        if holds { return true }
        if wake.expired { return false }
        await withTaskCancellationHandler {
            await wake.next()
        } onCancel: {
            Task { @MainActor in wake.ring() }
        }
    }
}

/// One waiter's alarm: a change, the deadline or a cancellation rings it, and a ring that comes
/// before the waiter sleeps is kept, so none is lost and the continuation resumes once.
private final class Wake {
    var expired = false
    private var rung = false
    private var waiter: CheckedContinuation<Void, Never>?

    func ring() {
        guard let waiter else {
            rung = true
            return
        }
        self.waiter = nil
        waiter.resume()
    }

    func next() async {
        guard !rung else {
            rung = false
            return
        }
        await withCheckedContinuation { waiter = $0 }
    }
}
