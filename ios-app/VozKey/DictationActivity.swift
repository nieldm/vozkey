import ActivityKit
import Foundation

/// Drives the dictation Live Activity: start, throttled transcript updates, end.
@MainActor
final class DictationActivity {
    private typealias State = DictationActivityAttributes.ContentState

    private var activity: Activity<DictationActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var pendingUpdate: Task<Void, Never>?
    private var latest = State(phase: .recording, transcript: "")

    static let maxTranscript = 120

    func start(icon: String, name: String, symbol: String) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        latest = State(phase: .recording, transcript: "")
        let attributes = DictationActivityAttributes(targetIcon: icon, targetName: name, targetSymbol: symbol)
        activity = try? Activity.request(attributes: attributes, content: .init(state: latest, staleDate: nil))
        lastUpdate = .now
    }

    /// At most about one update per second; the last value always lands.
    func update(transcript: String) {
        guard activity != nil else { return }
        latest.transcript = Self.tail(transcript)
        let wait = 1 - Date.now.timeIntervalSince(lastUpdate)
        if wait <= 0 {
            push()
        } else if pendingUpdate == nil {
            pendingUpdate = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                self?.pendingUpdate = nil
                self?.push()
            }
        }
    }

    func sending(_ text: String) {
        latest = State(phase: .sending, transcript: Self.tail(text))
        push()
    }

    func end(success: Bool, message: String) {
        guard let activity else { return }
        pendingUpdate?.cancel()
        pendingUpdate = nil
        self.activity = nil
        let state = State(phase: success ? .sent : .failed, transcript: latest.transcript, message: message)
        let id = activity.id
        Task { await Self.end(id, state) }
    }

    private func push() {
        guard let activity else { return }
        pendingUpdate?.cancel()
        pendingUpdate = nil
        lastUpdate = .now
        let state = latest
        let id = activity.id
        Task { await Self.update(id, state) }
    }

    // Activity is not Sendable, so these look it up off the main actor by id instead of sending it.
    nonisolated private static func update(_ id: String, _ state: State) async {
        await find(id)?.update(.init(state: state, staleDate: nil))
    }

    nonisolated private static func end(_ id: String, _ state: State) async {
        await find(id)?.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 4))
    }

    nonisolated private static func find(_ id: String) -> Activity<DictationActivityAttributes>? {
        Activity<DictationActivityAttributes>.activities.first { $0.id == id }
    }

    /// Keeps the end of the transcript, which is what the user is saying now.
    static func tail(_ text: String) -> String {
        guard text.count > maxTranscript else { return text }
        return "…" + text.suffix(maxTranscript - 1)
    }
}
