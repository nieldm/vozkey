import SwiftUI

extension SpokenReplyPlugin {
    func settingsView() -> AnyView { AnyView(SpokenReplyView(plugin: self)) }
}

/// The voice of every answer, the system's or Kitten (its model, its voice and the licences), the rate and
/// «Probar voz». It lives above the Plugins layer because the voice is the app's, not the plugin's.
private struct SpokenReplyView: View {
    @Bindable var plugin: SpokenReplyPlugin
    @Bindable var voice = VoiceSettings.shared
    var library = Libraries.kitten
    var router = VoiceRouter.shared

    private var kitten: Bool { voice.engine == .kitten }

    var body: some View {
        Section {
            Picker("Voz", selection: $voice.engine) {
                Text("Del sistema").tag(VoiceEngine.system)
                Text("Kitten").tag(VoiceEngine.kitten)
            }
            .accessibilityIdentifier("voiceEngine")
            if kitten { kittenRows }
            LabeledContent("Velocidad") {
                Text(plugin.rate.formatted(.percent.precision(.fractionLength(0))))
            }
            Slider(value: $plugin.rate, in: SpokenReplyPlugin.rates, step: 0.1)
                .accessibilityIdentifier("spokenReplyRate")
            Button("Probar voz", systemImage: "speaker.wave.2") { Task { await plugin.tryVoice() } }
                .accessibilityIdentifier("spokenReplyTry")
            if kitten {
                NavigationLink("Licencias") { NoticesView() }
                    .accessibilityIdentifier("voiceLicenses")
            }
        } header: {
            Text("Ajustes")
        } footer: {
            if kitten {
                Text("Kitten habla en español, en el iPhone y sin conexión. En otro idioma, o sin el modelo, habla la voz del sistema.")
            }
        }
    }

    @ViewBuilder private var kittenRows: some View {
        let model = KittenVoiceModel.nano
        ModelRow(model: model, state: library.state(of: model), size: library.sizes[model], selected: library.state(of: model) == .ready,
                 select: {}, download: { library.download(model) }, cancel: { library.cancel(model) },
                 delete: { Task { await library.delete(model) } })
        if let failure = router.kittenFailure {
            Label("Kitten no pudo hablar: \(failure)", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("kittenFailure")
        }
        Picker("Voz de Kitten", selection: $voice.kittenVoice) {
            ForEach(KittenVoice.allCases) { Text($0.name).tag($0) }
        }
        .accessibilityIdentifier("kittenVoice")
    }
}

/// «Licencias»: the notices of Kitten TTS and ONNX Runtime, bundled as `THIRD_PARTY_NOTICES.txt`. Some 6,500 lines,
/// so they are laid out paragraph by paragraph as they scroll in, not as one text.
private struct NoticesView: View {
    private let paragraphs = (Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
        .components(separatedBy: "\n\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    Text(paragraphs[index])
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .readableColumn()
            .padding(.vertical)
        }
        .navigationTitle("Licencias")
        .themedScreen()
        .accessibilityIdentifier("voiceNotices")
    }
}
