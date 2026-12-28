import SwiftUI

/// «Pegar texto» over the main screen, with the mic: a place to write, or to see what the board types
/// when it is this iPhone's keyboard.
struct WriteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    let link: any BoardLink
    let phase: Dictation.Phase
    let status: String
    let toggle: () -> Void

    var body: some View {
        NavigationStack {
            PasteView(link: link, focusOnAppear: true, title: "Escribir")
                .safeAreaInset(edge: .top) {
                    Text(status)
                        .font(theme.fonts.caption)
                        .foregroundStyle(theme.palette.secondaryText)
                        .lineLimit(1)
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cerrar", systemImage: "xmark") { dismiss() }
                            .accessibilityIdentifier("writeClose")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(phase == .listening ? "Parar y publicar" : "Dictar",
                               systemImage: phase == .listening ? "stop.fill" : "mic.fill", action: toggle)
                            .tint(phase == .listening ? theme.palette.recording : nil)
                            .disabled(phase == .preparing || phase == .finishing)
                            .accessibilityIdentifier("writeMic")
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
