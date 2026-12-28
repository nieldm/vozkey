import SwiftUI

/// The Llavero: the Credenciales, and the only place that sends one. Tapping a Credencial offers what
/// to type; each send asks for Face ID. Passwords never show here.
struct LlaveroView: View {
    let store: CredentialStore
    let runner: CredentialRunner
    @State private var chosen: Credential?
    @State private var editing: Credential?
    @State private var adding = false
    @State private var status: String?
    @Environment(\.theme) private var theme

    var body: some View {
        List {
            Section {
                ForEach(store.items) { credential in
                    // Without a board there is nothing to type on, so a tap edits it.
                    Button { if runner.hasBoard { chosen = credential } else { editing = credential } } label: { row(credential) }
                        .accessibilityIdentifier("credential-\(credential.name)")
                        .swipeActions {
                            Button("Borrar", role: .destructive) { delete(credential) }
                            Button("Editar") { editing = credential }
                        }
                }
            } footer: {
                if runner.hasBoard {
                    Text("Toca una Credencial para teclearla en el Ordenador activo. Siempre se pide Face ID, y no queda en el Historial.")
                } else {
                    Text("Sin placa: las Credenciales se guardan aquí, pero teclearlas en un Ordenador necesita la placa VozKey.")
                        .accessibilityIdentifier("llaveroNoBoard")
                }
            }
            .themedRow()
            if let status {
                Text(status).font(theme.fonts.caption).accessibilityIdentifier("llaveroStatus")
                    .themedRow()
            }
        }
        .overlay {
            if store.items.isEmpty {
                ContentUnavailableView("Sin Credenciales", systemImage: "key",
                                       description: Text("Guarda un usuario y una contraseña para teclearlos sin dictarlos."))
            }
        }
        .navigationTitle("Llavero")
        .themedScreen()
        .toolbar {
            Button("Nueva Credencial", systemImage: "plus") { adding = true }
                .accessibilityIdentifier("newCredential")
        }
        .confirmationDialog(chosen?.name ?? "", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                            titleVisibility: .visible, presenting: chosen) { credential in
            Button("Usuario + Tab + contraseña") { send(credential, .login) }
            Button("Solo usuario") { send(credential, .username) }
            Button("Solo contraseña") { send(credential, .password) }
            Button("Editar") { editing = credential }
        } message: { _ in
            Text(runner.destination.map { String(localized: "Se teclea en \($0).") } ?? String(localized: "VozKey no está conectado"))
        }
        .sheet(isPresented: $adding) { CredentialEditor(store: store, runner: runner, credential: nil) }
        .sheet(item: $editing) { CredentialEditor(store: store, runner: runner, credential: $0) }
    }

    private func row(_ credential: Credential) -> some View {
        VStack(alignment: .leading) {
            Text(credential.name).foregroundStyle(theme.palette.text)
            HStack {
                Text(credential.username)
                Text(verbatim: "••••••").accessibilityLabel("Contraseña oculta")
            }
            .font(theme.fonts.caption).foregroundStyle(.secondary)
        }
    }

    private func send(_ credential: Credential, _ part: CredentialPart) {
        Task {
            do {
                try await runner.send(credential, part)
                status = String(localized: "Credencial enviada: \(credential.name)")
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func delete(_ credential: Credential) {
        do { try store.delete(credential.id) } catch { status = error.localizedDescription }
    }
}
