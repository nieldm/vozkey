import AuthenticationServices
import SwiftUI

extension SpotifyPlugin {
    func settingsView() -> AnyView { AnyView(SpotifyView(plugin: self)) }
}

/// The account: why it cannot connect without a client ID, «Conectar con Spotify», or connected.
/// «Olvidar cuenta» below, in Ajustes > Plugins, removes the tokens.
private struct SpotifyView: View {
    let plugin: SpotifyPlugin
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var error: String?
    @State private var connecting = false

    var body: some View {
        Section("Ajustes") { content }
    }

    @ViewBuilder private var content: some View {
        if !plugin.auth.isConfigured {
            Text("""
                Esta compilación no tiene un client ID de Spotify. Crea una app en developer.spotify.com \
                con la URI de redirección \(SpotifyConfig.redirectURI) y pon su client ID en SPOTIFY_CLIENT_ID.
                """)
                .font(.footnote)
                .accessibilityIdentifier("spotifyNotConfigured")
        } else if plugin.loggedIn {
            Label("Cuenta conectada", systemImage: "checkmark.circle")
                .accessibilityIdentifier("spotifyConnected")
        } else {
            Button("Conectar con Spotify", systemImage: "person.crop.circle.badge.plus") { connect() }
                .disabled(connecting)
                .accessibilityIdentifier("spotifyConnect")
            Text(error ?? String(localized: "Controlar la reproducción necesita Spotify Premium."))
                .font(.footnote)
                .foregroundStyle(error == nil ? Color.secondary : Color.red)
        }
    }

    private func connect() {
        connecting = true
        Task {
            defer { connecting = false }
            do {
                try await plugin.login { url in
                    try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: SpotifyConfig.callbackScheme,
                                                                    preferredBrowserSession: .ephemeral)
                }
                error = nil
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
