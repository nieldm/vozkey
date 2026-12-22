#if DEBUG
import SwiftUI

extension DemoPlugin {
    func settingsView() -> AnyView { AnyView(DemoPluginView(plugin: self)) }
}

private struct DemoPluginView: View {
    @Bindable var plugin: DemoPlugin

    var body: some View {
        Section("Ajustes") { content }
    }

    @ViewBuilder private var content: some View {
        TextField("Saludo", text: $plugin.greeting)
            .accessibilityIdentifier("demoGreeting")
        if plugin.connected {
            Label("Cuenta conectada", systemImage: "checkmark.circle")
        } else {
            Button("Conectar cuenta de prueba") { plugin.connect() }
                .accessibilityIdentifier("demoConnect")
        }
    }
}
#endif
