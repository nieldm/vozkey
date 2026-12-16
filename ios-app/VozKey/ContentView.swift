import SwiftUI

struct ContentView: View {
    let link: VozKeyLink
    let dictation: Dictation
    @State private var status = ""
    @State private var lastSent = ""

    var body: some View {
        NavigationStack {
            main
                .toolbar {
                    NavigationLink {
                        TargetsView(link: link)
                    } label: {
                        Label("Destinos", systemImage: "display.2")
                    }
                    .accessibilityIdentifier("targetsButton")
                }
        }
    }

    private var main: some View {
        VStack(spacing: 24) {
            Label(linkLabel, systemImage: link.state == .ready ? "keyboard.fill" : "keyboard")
                .foregroundStyle(link.state == .ready ? .green : .secondary)
                .accessibilityIdentifier("linkState")

            ScrollView {
                Text(dictation.phase == .idle ? lastSent : dictation.transcript)
                    .font(.title3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("transcript")
            }
            .frame(maxHeight: .infinity)

            Text(status)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("status")

            Button(action: toggle) {
                Image(systemName: dictation.phase == .listening ? "stop.circle.fill" : "mic.circle.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(dictation.phase == .listening ? .red : .accentColor)
            }
            .disabled(dictation.phase == .preparing || dictation.phase == .finishing)
            .accessibilityLabel(dictation.phase == .listening ? "Parar y enviar" : "Dictar")
            .accessibilityIdentifier("micButton")
        }
        .padding()
        .onReceive(NotificationCenter.default.publisher(for: DictateRequest.notification)) { _ in startFromIntent() }
        .onAppear(perform: startFromIntent)
        .onChange(of: dictation.lastError) { _, error in if let error { status = error } }
        .onChange(of: link.lastError) { _, error in if let error { status = error } }
    }

    private var linkLabel: String {
        switch link.state {
        case .bluetoothOff: "Bluetooth apagado"
        case .searching: "Buscando VozKey…"
        case .connecting: "Conectando…"
        case .ready: link.sending ? "Enviando…" : "VozKey conectado"
        }
    }

    private func startFromIntent() {
        guard DictateRequest.pending, dictation.phase == .idle else { return }
        DictateRequest.pending = false
        toggle()
    }

    private func toggle() {
        Task {
            switch dictation.phase {
            case .idle:
                status = "Escuchando…"
                await dictation.start()
            case .listening:
                let text = await dictation.stop()
                guard !text.isEmpty else { status = "No se oyó nada"; return }
                lastSent = text
                do {
                    try await link.send(text: text)
                    status = "Enviado"
                } catch {
                    status = error.localizedDescription
                }
            case .preparing, .finishing:
                break
            }
        }
    }
}
