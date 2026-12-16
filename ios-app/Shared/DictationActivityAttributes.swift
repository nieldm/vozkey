import ActivityKit
import Foundation

/// Shared by the app (starts and updates) and the LiveActivity extension (renders).
nonisolated struct DictationActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Hashable, Sendable {
            case recording, sending, sent, failed
        }

        var phase: Phase
        /// Tail of the live transcript, already truncated by the app.
        var transcript: String
        var message: String?
        /// The active target lives in the state, not the attributes, so a switch shows at once.
        var target: Target
        /// The voice command just run, shown for a moment with an animation.
        var command: Command?
    }

    nonisolated struct Target: Codable, Hashable, Sendable {
        /// Emoji icon or empty.
        var icon: String
        /// "Hueco 2", "Todos", "USB" or the board's name.
        var name: String
        /// SF Symbol used when there is no emoji icon.
        var symbol: String
    }

    nonisolated struct Command: Codable, Hashable, Sendable {
        var label: String
        var symbol: String
    }
}
