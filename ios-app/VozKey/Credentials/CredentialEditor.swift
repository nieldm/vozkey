import SwiftUI

/// Creates a Credencial or edits one. An existing password stays hidden and unread until Face ID
/// reveals it; left empty, it is kept.
struct CredentialEditor: View {
    let store: CredentialStore
    let runner: CredentialRunner
    let credential: Credential?
    @State private var draft = Credential(name: "", username: "")
    @State private var password = ""
    @State private var revealed = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $draft.name, prompt: Text(verbatim: "Netflix"))
                        .accessibilityIdentifier("credentialName")
                    TextField("Usuario", text: $draft.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("credentialUsername")
                    passwordField
                }
                .themedRow()
                Section {
                    Toggle("Enter al final", isOn: $draft.pressEnter)
                } footer: {
                    Text("Tras «Usuario + Tab + contraseña», pulsa Enter para entrar.")
                }
                .themedRow()
                if let error {
                    Text(error).foregroundStyle(theme.palette.recording).font(theme.fonts.caption).themedRow()
                }
            }
            .themedScreen()
            .navigationTitle(credential == nil ? "Nueva Credencial" : "Editar Credencial")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save)
                        .disabled(draft.name.isEmpty || (credential == nil && password.isEmpty))
                        .accessibilityIdentifier("saveCredential")
                }
            }
        }
        .onAppear { if let credential { draft = credential } }
    }

    @ViewBuilder
    private var passwordField: some View {
        if revealed {
            TextField("Contraseña", text: $password).textInputAutocapitalization(.never).autocorrectionDisabled()
                .monospaced()
        } else {
            HStack {
                SecureField("Contraseña", text: $password, prompt: credential == nil ? nil : Text(verbatim: "••••••"))
                    .accessibilityIdentifier("credentialPassword")
                if let credential {
                    Button("Ver", systemImage: "eye") { reveal(credential) }.labelStyle(.iconOnly)
                        .accessibilityLabel("Ver la contraseña")
                }
            }
        }
    }

    private func reveal(_ credential: Credential) {
        Task {
            do {
                password = try await runner.reveal(credential)
                revealed = true
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func save() {
        do {
            if credential == nil {
                try store.add(draft, password: password)
            } else {
                try store.update(draft, password: password.isEmpty ? nil : password)
            }
            // iOS offers to save a password still in a field that goes away; empty, it asks nothing.
            password = ""
            Task { dismiss() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
