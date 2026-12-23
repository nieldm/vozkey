import SwiftUI

/// «VozKey descartar» and its Deshacer: the discarded text goes to the Historial and can come back
/// for a few seconds by tapping «Borrado · Deshacer» or saying «deshacer».
extension ContentView {
    /// Spoken commands while listening. Except «VozKey descartar», the text heard before the command is sent first.
    func handle(_ commands: [VoiceCommand], _ text: String) {
        activity.update(transcript: "")
        if commands == [.clear], ayudante.pending != nil {
            ayudante.cancel()
            status = String(localized: "Cancelado")
            return
        }
        if commands == [.clear] {
            HistoryStore.shared.record(.clear, cleared: text)
            clearUndo.cleared(text)
            status = String(localized: "Descartado")
            activity.command(status, symbol: "trash")
            return
        }
        if commands == [.undo] { return undoClear() }
        Task { await dispatch(commands, text) }
    }

    /// Puts the cleared text back in the dictation; when no dictation runs, it is kept in the
    /// Historial as an unsent dictation, to send from there.
    func undoClear() {
        guard let text = clearUndo.take() else {
            status = String(localized: "Nada que deshacer")
            return
        }
        if dictation.phase == .listening {
            dictation.restore(text)
            activity.update(transcript: dictation.transcript)
        } else {
            HistoryStore.shared.mark(HistoryStore.shared.record(text), sent: false, error: String(localized: "Restaurado"))
        }
        status = String(localized: "Restaurado")
    }

    @ViewBuilder
    var statusLine: some View {
        if clearUndo.canUndo {
            Button(String(localized: "Descartado · Deshacer"), systemImage: "arrow.uturn.backward", action: undoClear)
                .font(theme.fonts.caption)
                .accessibilityIdentifier("undoClear")
        } else {
            Text(status)
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .accessibilityIdentifier("status")
        }
    }

    #if DEBUG
    /// -VozKeyClearDemo: a «VozKey descartar» as if dictated, for the Maestro flow.
    func clearDemo() {
        guard ProcessInfo.processInfo.arguments.contains("-VozKeyClearDemo"), !Self.clearDemoRan else { return }
        Self.clearDemoRan = true
        handle([.clear], "Texto de prueba que se borró por error")
    }

    @MainActor private static var clearDemoRan = false
    #endif
}
