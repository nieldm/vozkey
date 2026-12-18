import SwiftUI

/// Turn polishing on, pick the model that does it, and edit what it is told.
struct PolishSettingsView: View {
    @Bindable var postProcessor: PostProcessor
    var library = Libraries.polish

    var body: some View {
        Form {
            Section {
                Toggle("Pulir el dictado", isOn: $postProcessor.enabled)
                    .disabled(postProcessor.unavailableReason != nil && !postProcessor.enabled)
                if let reason = postProcessor.unavailableReason {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } footer: {
                Text("Quita repeticiones y muletillas y arregla la puntuación, en el iPhone y sin conexión.")
            }
            Section {
                ForEach(PolishModel.allCases) { model in
                    ModelRow(model: model, state: library.state(of: model), size: library.sizes[model],
                             selected: postProcessor.model == model,
                             select: { postProcessor.model = model },
                             download: { library.download(model) },
                             cancel: { library.cancel(model) },
                             delete: { delete(model) })
                }
            } header: {
                Text("Modelo")
            } footer: {
                Text("Qwen y Gemma son modelos abiertos que corren en el iPhone. Si tardan más de 6 s, se envía el texto sin pulir.")
            }
            if postProcessor.enabled {
                Section {
                    NavigationLink {
                        PromptEditor(prompt: $postProcessor.prompt)
                    } label: {
                        LabeledContent("Prompt", value: postProcessor.prompt == PostProcessor.defaultPrompt ? "Original" : "Editado")
                    }
                    NavigationLink {
                        VocabularyEditor(words: $postProcessor.vocabulary)
                    } label: {
                        LabeledContent("Vocabulario", value: "\(postProcessor.vocabulary.filter { !$0.isEmpty }.count)")
                    }
                    Toggle("Filtro de seguridad", isOn: $postProcessor.filter)
                        .accessibilityIdentifier("polishFilterToggle")
                } footer: {
                    Text("El filtro descarta la respuesta si el modelo cambia o quita palabras, y entonces se envía tu texto tal cual. "
                         + "Apágalo si tu prompt pide reescribir, resumir o traducir.")
                }
            }
        }
        .navigationTitle("Pulir el dictado")
    }

    private func delete(_ model: PolishModel) {
        if postProcessor.model == model { postProcessor.model = .apple }
        Task { await library.delete(model) }
    }
}

/// The instructions every polish model gets. Your vocabulary is added after them.
private struct PromptEditor: View {
    @Binding var prompt: String

    var body: some View {
        TextEditor(text: $prompt)
            .font(.callout.monospaced())
            .autocorrectionDisabled()
            .padding(.horizontal)
            .accessibilityIdentifier("promptEditor")
            .navigationTitle("Prompt")
            .toolbar {
                Button("Restaurar") { prompt = PostProcessor.defaultPrompt }
                    .disabled(prompt == PostProcessor.defaultPrompt)
            }
    }
}
