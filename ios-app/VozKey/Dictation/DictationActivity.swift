import ActivityKit
import Foundation

/// Drives the dictation Live Activity: start, throttled transcript updates, end.
@MainActor
final class DictationActivity {
    private typealias State = DictationActivityAttributes.ContentState

    private var activity: Activity<DictationActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var pendingUpdate: Task<Void, Never>?
    private typealias Target = DictationActivityAttributes.Target
    private var latest = State(phase: .recording, transcript: "", target: Target(icon: "", name: "", symbol: "keyboard"))
    private var clearCommand: Task<Void, Never>?

    static let maxTranscript = 120

    /// While dictating, the activity is renewed every `heartbeat`. If the app is ended, nobody renews it
    /// and after `lifetime` the system marks it stale: the widget then says that VozKey stopped.
    private static let heartbeat = Duration.seconds(20)
    nonisolated private static let lifetime: TimeInterval = 45
    private var beating: Task<Void, Never>?

    /// Ends activities left by an earlier run of the app (killed or crashed while dictating):
    /// this instance does not know them, so they would keep showing "listening" for good.
    func endStale() {
        let current = activity?.id
        let stale = Activity<DictationActivityAttributes>.activities.map(\.id).filter { $0 != current }
        guard !stale.isEmpty else { return }
        Task {
            for id in stale { await Self.find(id)?.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func start(icon: String, name: String, symbol: String) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endStale()
        latest = State(phase: .recording, transcript: "", target: Target(icon: icon, name: name, symbol: symbol))
        latest.since = .now
        activity = try? Activity.request(attributes: DictationActivityAttributes(), content: .init(state: latest, staleDate: .now + Self.lifetime))
        lastUpdate = .now
        beating?.cancel()
        beating = Task { [weak self] in
            while true {
                try? await Task.sleep(for: Self.heartbeat)
                guard !Task.isCancelled, let self else { return }
                self.push()
            }
        }
    }

    /// At most about one update per second; the last value always lands.
    func update(transcript: String) {
        let tail = Self.tail(transcript)
        guard activity != nil, tail != latest.transcript else { return }
        latest.transcript = tail
        pushSoon()
    }

    /// The voice's bars, from the mic levels (0 to 1). In silence they stay flat and nothing is sent.
    func hear(_ levels: [Float]) {
        let bars = Self.bars(levels)
        guard activity != nil, latest.phase == .recording, bars != latest.bars else { return }
        latest.bars = bars
        pushSoon()
    }

    /// The loudest level of each fifth of the last levels, in steps of 0 to 4.
    static func bars(_ levels: [Float]) -> [Int] {
        let count = State.barCount, recent = Array(levels.suffix(count * 2))
        guard recent.count == count * 2 else { return Array(repeating: 0, count: count) }
        return (0..<count).map { Int((max(recent[$0 * 2], recent[$0 * 2 + 1]) * 4).rounded()) }
    }

    private func pushSoon() {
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

    func setTarget(icon: String, name: String, symbol: String) {
        let target = Target(icon: icon, name: name, symbol: symbol)
        guard activity != nil, target != latest.target else { return }
        latest.target = target
        push()
    }

    /// Shows the command's name for three seconds, and then it stays as the last one run.
    func command(_ label: String, symbol: String) {
        guard activity != nil else { return }
        let command = DictationActivityAttributes.Command(label: label, symbol: symbol)
        latest.command = command
        latest.lastCommand = command
        push()
        clearCommand?.cancel()
        clearCommand = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.latest.command = nil
            self.push()
        }
    }

    func sending(_ text: String) {
        guard activity != nil else { return }
        latest.phase = .sending
        latest.transcript = Self.tail(text)
        push()
    }

    func end(success: Bool, message: String) {
        guard let activity else { return }
        pendingUpdate?.cancel()
        pendingUpdate = nil
        self.activity = nil
        beating?.cancel()
        clearCommand?.cancel()
        var state = latest
        state.phase = success ? .sent : .failed
        state.message = message
        state.command = nil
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
        await find(id)?.update(.init(state: state, staleDate: .now + lifetime))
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
