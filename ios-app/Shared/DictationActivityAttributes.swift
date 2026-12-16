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
    }

    /// Emoji icon or empty.
    var targetIcon: String
    /// "Hueco 2", "Todos", "USB" or the board's name.
    var targetName: String
    /// SF Symbol used when there is no emoji icon.
    var targetSymbol: String
}
