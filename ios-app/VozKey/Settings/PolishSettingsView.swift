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
                        PromptEditor(title: "Prompt", prompt: $postProcessor.prompt, original: PostProcessor.defaultPrompt)
                    } label: {
                        LabeledContent("Prompt", value: postProcessor.isDefaultPrompt ? String(localized: "Original") : String(localized: "Editado"))
                    }
                    NavigationLink {
                        PromptEditor(title: "Prompt de respuesta", prompt: $postProcessor.answerPrompt,
                                     original: PostProcessor.defaultAnswerPrompt)
                    } label: {
                        LabeledContent("Prompt de respuesta",
                                       value: postProcessor.isDefaultAnswerPrompt ? String(localized: "Original") : String(localized: "Editado"))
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
                         + "Apágalo si tu prompt pide reescribir, resumir o traducir. "
                         + "En los prompts, {idioma} se cambia por el idioma principal de Modelo de voz. "
                         + "Empieza con «procesa» para que responda en vez de corregir: «procesa suma dos más dos» escribe 4.")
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

/// The instructions the model gets, with a button back to the original text.
private struct PromptEditor: View {
    let title: String
    @Binding var prompt: String
    let original: String

    var body: some View {
        TextEditor(text: $prompt)
            .font(.callout.monospaced())
            .autocorrectionDisabled()
            .padding(.horizontal)
            .accessibilityIdentifier("promptEditor")
            .navigationTitle(title)
            .toolbar {
                Button("Restaurar") { prompt = original }
                    .disabled(prompt == original)
            }
    }
}
