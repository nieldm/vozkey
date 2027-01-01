import SwiftUI

/// Signs in to Codex with a device code, picks its model, and tests it with a word.
struct CodexAccountSection: View {
    @Bindable var account = CodexAccount.shared
    @Environment(\.openURL) private var openURL
    @State private var code: CodexAccount.DeviceCode?
    @State private var signIn: Task<Void, Never>?
    @State private var result: Result<Duration, any Error>?
    @State private var testing = false

    var body: some View {
        Section {
            if account.isSignedIn { signedIn } else { signedOut }
        } header: {
            Text("Cuenta de Codex")
        } footer: {
            Text("""
                Usa tu suscripción de ChatGPT, como Codex, sin clave de API. Tu texto se envía a OpenAI. \
                La sesión se guarda en el Llavero de este iPhone y no va en las copias de seguridad. \
                No es una API que OpenAI ofrezca a otras apps: puede dejar de funcionar.
                """)
        }
        .onDisappear { signIn?.cancel() }
    }

    @ViewBuilder private var signedIn: some View {
        LabeledContent("Cuenta", value: account.tokens?.email ?? account.tokens?.accountID ?? "ChatGPT")
        if let plan = account.tokens?.plan { LabeledContent("Plan", value: plan.capitalized) }
        Picker("Modelo", selection: $account.model) {
            Text("El primero de la lista").tag("")
            ForEach(account.models, id: \.self) { Text($0).tag($0) }
            if !account.model.isEmpty, !account.models.contains(account.model) { Text(account.model).tag(account.model) }
        }
        .accessibilityIdentifier("codexModel")
        .task { _ = try? await account.loadModels() }
        Button(action: test) {
            HStack {
                Text("Probar")
                Spacer()
                outcome
            }
        }
        .disabled(testing)
        .accessibilityIdentifier("codexTest")
        Button("Cerrar sesión", role: .destructive) {
            account.signOut()
            result = nil
        }
    }

    @ViewBuilder private var signedOut: some View {
        if let code {
            VStack(alignment: .leading, spacing: 8) {
                Text("Escribe este código en la página de OpenAI:")
                Text(code.userCode)
                    .font(.title.monospaced().bold())
                    .textSelection(.enabled)
                    .accessibilityIdentifier("codexUserCode")
                HStack {
                    ProgressView()
                    Text("Esperando…").foregroundStyle(.secondary)
                }
            }
            Button("Copiar y abrir la página") {
                UIPasteboard.general.string = code.userCode
                openURL(CodexAccount.verificationURL)
            }
            Button("Cancelar", role: .cancel) { stopSignIn() }
        } else {
            Button("Conectar cuenta", action: startSignIn)
                .accessibilityIdentifier("codexSignIn")
        }
        if case .failure(let error) = result {
            Text(error.localizedDescription).font(.caption).foregroundStyle(.red)
        }
    }

    @ViewBuilder private var outcome: some View {
        if testing {
            ProgressView()
        } else {
            switch result {
            case .success(let time):
                Label(time.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow)), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .failure(let error):
                Text(error.localizedDescription).font(.caption).foregroundStyle(.red).multilineTextAlignment(.trailing)
            case nil: EmptyView()
            }
        }
    }

    private func startSignIn() {
        result = nil
        signIn = Task {
            do {
                let code = try await account.requestCode()
                self.code = code
                try await account.finishSignIn(code)
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                result = .failure(error)
            }
            self.code = nil
        }
    }

    private func stopSignIn() {
        signIn?.cancel()
        signIn = nil
        code = nil
    }

    private func test() {
        result = nil
        testing = true
        Task {
            let start = ContinuousClock.now
            do {
                _ = try await account.reply(to: "Hola", instructions: "Responde solo: hola", within: .seconds(20))
                result = .success(ContinuousClock.now - start)
            } catch {
                result = .failure(error)
            }
            testing = false
        }
    }
}
