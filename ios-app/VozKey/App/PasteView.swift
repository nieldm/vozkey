import SwiftUI

/// Paste or type a text and send it to the active target as it is (no commands, no abbreviations). It is kept in the Historial like a dictation.
struct PasteView: View {
    @Environment(\.theme) private var theme
    let link: any BoardLink
    /// The cursor is in the text from the start.
    var focusOnAppear = false
    var title: LocalizedStringKey = "Pegar texto"
    @State private var text = ""
    @State private var status = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .focused($focused)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .accessibilityIdentifier("pasteText")
                if text.isEmpty {
                    Text("Escribe o pega aquí el texto. Se envía tal cual, sin comandos ni abreviaturas.")
                        .foregroundStyle(theme.palette.tertiaryText)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: theme.radius).fill(theme.palette.surface))
            .overlay(RoundedRectangle(cornerRadius: theme.radius).stroke(theme.palette.border, lineWidth: theme.borderWidth))
            HStack {
                // PasteButton reads the clipboard without the "Allow Paste" prompt.
                PasteButton(payloadType: String.self) { strings in
                    if let s = strings.first { text = s }
                }
                .buttonBorderShape(.capsule)
                Spacer()
                Text(status).font(theme.fonts.caption).foregroundStyle(theme.palette.secondaryText)
                Button("Vaciar", systemImage: "trash", role: .destructive) { text = "" }
                    .labelStyle(.iconOnly)
                    .disabled(text.isEmpty)
            }
            if link.hasBoard {
                Button { send() } label: {
                    Label("Publicar", systemImage: "paperplane.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(text.isEmpty || link.sending)
                .accessibilityIdentifier("pasteSend")
            } else {
                Label("Sin placa: publicar teclea el texto en un Ordenador a través de la placa VozKey. Enciéndela y la app se conecta sola.",
                      systemImage: "cable.connector.slash")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("pasteNoBoard")
            }
        }
        .padding(.vertical)
        .readableColumn()
        .themedScreen()
        .navigationTitle(title)
        .onAppear { if focusOnAppear { focused = true } }
    }

    private func send() {
        focused = false
        let toSend = text
        let entry = HistoryStore.shared.record(toSend)
        Task {
            do {
                status = String(localized: "Enviando…")
                try await link.send(text: toSend)
                HistoryStore.shared.mark(entry, sent: true)
                status = String(localized: "Enviado")
            } catch {
                HistoryStore.shared.mark(entry, sent: false, error: error.localizedDescription)
                status = error.localizedDescription
            }
        }
    }
}
