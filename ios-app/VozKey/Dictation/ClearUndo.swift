import Foundation
import Observation

/// What the last «VozKey descartar» discarded, which Deshacer brings back for a few seconds.
/// After that it is only in the Historial.
@MainActor @Observable
final class ClearUndo {
    static let window: Duration = .seconds(8)

    /// The discarded text while it can still be undone.
    private(set) var text: String?
    private let duration: Duration
    private var expiry: Task<Void, Never>?

    init(window: Duration = ClearUndo.window) { duration = window }

    var canUndo: Bool { text != nil }

    /// A clear ran: `text` can be undone until the window closes or another clear replaces it.
    func cleared(_ text: String) {
        expiry?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { self.text = nil; return }
        self.text = trimmed
        let duration = duration
        expiry = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.text = nil
        }
    }

    /// The text to restore, once: nil when the window has closed.
    func take() -> String? {
        expiry?.cancel()
        defer { text = nil }
        return text
    }
}
