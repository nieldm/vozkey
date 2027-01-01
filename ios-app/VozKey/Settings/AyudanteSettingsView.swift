import SwiftUI

/// «Ayudante»: the model that thinks and whether it may act.
struct AyudanteSettingsView: View {
    @Bindable var settings = AyudanteSettings.shared
    var library = Libraries.polish

    private var models: [PolishModel] {
        PolishModel.allCases.filter { library.state(of: $0) == .ready || $0 == settings.model }
    }
    private var effective: PolishModel { settings.model ?? PostProcessor.shared.model }

    var body: some View {
        Form {
            Section {
                Picker("Modelo", selection: $settings.model) {
                    Text("El mismo de Pulir").tag(PolishModel?.none)
                    ForEach(models) { Text($0.name).tag(PolishModel?.some($0)) }
                }
                .accessibilityIdentifier("ayudanteModel")
                if let reason = PostProcessor.shared.unavailableReason(for: effective) {
                    Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } footer: {
                Text("Di «VozKey» y lo que quieres. Un modelo externo entiende mejor las peticiones de varios pasos.")
            }
            Section {
                Toggle("Usar herramientas", isOn: $settings.usesTools)
                    .disabled(!effective.takesTools)
                    .accessibilityIdentifier("ayudanteTools")
            } footer: {
                if effective == .codex {
                    Text("Codex solo contesta y propone un comando.")
                } else if effective.needsGPU {
                    Text("Qwen y Gemma solo contestan y proponen un comando.")
                } else {
                    Text("""
                        Escribe, pulsa teclas, abre apps, usa tus Atajos y plugins y contrata agentes. Pregunta antes de ejecutar un comando, \
                        parar un agente o pulsar Intro tras escribir. Con un modelo externo, los nombres de tus apps y ventanas y lo que \
                        dicen los agentes también van a ese servidor.
                        """)
                }
            }
            Section {
                Toggle("Seguir en una llamada", isOn: $settings.opensCall)
                    .accessibilityIdentifier("ayudanteOpensCall")
            } footer: {
                Text("Al decir «VozKey» se abre una llamada: habla sin repetir el nombre y di «colgar» para terminar. Sin esto, contesta una vez en la pantalla principal.")
            }
            if settings.model == .external { ExternalModelSection() }
            if settings.model == .codex { CodexAccountSection() }
        }
        .navigationTitle("Ayudante")
    }
}
