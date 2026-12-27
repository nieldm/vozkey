import SwiftUI

/// The server, model and key of «Modelo externo», and a test that asks it for a word.
struct ExternalModelSection: View {
    @Bindable var external = ExternalModel.shared
    @State private var key = ""
    @State private var result: Result<Duration, any Error>?
    @State private var testing = false

    var body: some View {
        Section {
            TextField("https://api.openai.com/v1", text: $external.address)
                .keyboardType(.URL)
                .accessibilityIdentifier("externalAddress")
            TextField("Nombre del modelo", text: $external.name)
                .accessibilityIdentifier("externalName")
            SecureField("Clave de API (opcional)", text: $key)
                .accessibilityIdentifier("externalKey")
                .onSubmit(saveKey)
            Button(action: test) {
                HStack {
                    Text("Probar")
                    Spacer()
                    outcome
                }
            }
            .disabled(testing || !external.isConfigured)
            .accessibilityIdentifier("externalTest")
        } header: {
            Text("Modelo externo")
        } footer: {
            Text("""
                Vale cualquier servidor con la API de OpenAI: OpenAI, OpenRouter, Groq, o Ollama y LM Studio en tu Mac. \
                Tu texto se envía a ese servidor. La clave se guarda en el Llavero de este iPhone, solo para esa dirección, \
                y no va en las copias de seguridad.
                """)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onAppear { key = external.key }
        // Another server has its own key.
        .onChange(of: external.endpoint?.host()) { key = external.key }
        .onDisappear(perform: saveKey)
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

    private func saveKey() {
        guard key != external.key else { return }
        do { try external.saveKey(key) } catch { result = .failure(error) }
    }

    private func test() {
        result = nil
        saveKey()
        guard result == nil else { return }
        testing = true
        Task {
            let start = ContinuousClock.now
            do {
                _ = try await external.reply(to: "Hola", instructions: "Responde solo: hola", within: .seconds(20))
                result = .success(ContinuousClock.now - start)
            } catch {
                result = .failure(error)
            }
            testing = false
        }
    }
}
