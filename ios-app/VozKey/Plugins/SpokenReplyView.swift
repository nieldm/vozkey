import SwiftUI

extension SpokenReplyPlugin {
    func settingsView() -> AnyView { AnyView(SpokenReplyView(plugin: self)) }
}

/// The voice's rate and «Probar voz». The voice is the dictation language's.
private struct SpokenReplyView: View {
    @Bindable var plugin: SpokenReplyPlugin

    var body: some View {
        Section("Ajustes") { content }
    }

    @ViewBuilder private var content: some View {
        LabeledContent("Velocidad") {
            Text(plugin.rate.formatted(.percent.precision(.fractionLength(0))))
        }
        Slider(value: $plugin.rate, in: SpokenReplyPlugin.rates, step: 0.1)
            .accessibilityIdentifier("spokenReplyRate")
        Button("Probar voz", systemImage: "speaker.wave.2") { Task { await plugin.tryVoice() } }
            .accessibilityIdentifier("spokenReplyTry")
    }
}
