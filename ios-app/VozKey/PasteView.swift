import SwiftUI

/// Paste or type a text and send it to the active target as it is (no commands, no abbreviations).
struct PasteView: View {
    let link: VozKeyLink
    @State private var text = ""
    @State private var status = ""
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 200)
                    .focused($focused)
                    .accessibilityIdentifier("pasteText")
            } footer: {
                Text(status)
            }
            Section {
                // PasteButton reads the clipboard without the "Allow Paste" prompt.
                PasteButton(payloadType: String.self) { strings in
                    if let s = strings.first { text = s }
                }
                Button("Enviar", systemImage: "paperplane.fill") { send() }
                    .disabled(text.isEmpty || link.state != .ready || link.sending)
                    .accessibilityIdentifier("pasteSend")
                Button("Vaciar", systemImage: "trash", role: .destructive) { text = "" }
                    .disabled(text.isEmpty)
            }
        }
        .navigationTitle("Pegar texto")
    }

    private func send() {
        focused = false
        let toSend = text
        Task {
            do {
                status = "Enviando…"
                try await link.send(text: toSend)
                status = "Enviado"
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
