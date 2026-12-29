import SwiftUI

/// Pick the speech model, download or delete the local ones, and show or hide the response time.
struct SpeechModelSettingsView: View {
    @Bindable var settings = DictationSettings.shared
    var library = ModelLibrary.shared

    var body: some View {
        Form {
            Section {
                Picker("Idioma principal", selection: $settings.language) {
                    ForEach(SpeechLanguage.allCases) { Text($0.name).tag($0) }
                }
                .accessibilityIdentifier("languagePicker")
            } footer: {
                Text("""
                    Puedes mezclar palabras en inglés: al pulir se dejan tal cual. \
                    En Automático, Parakeet y Whisper detectan el idioma de cada frase y Apple usa el del iPhone.
                    """)
            }
            ForEach(SpeechModel.Family.allCases) { family in
                Section {
                    ForEach(SpeechModel.allCases.filter { $0.family == family }) { model in
                        ModelRow(model: model, state: library.state(of: model), size: library.sizes[model],
                                 selected: settings.model == model,
                                 select: { settings.model = model },
                                 download: { library.download(model) },
                                 cancel: { library.cancel(model) },
                                 delete: { delete(model) })
                    }
                } header: {
                    Text(family.rawValue)
                } footer: {
                    if family == .whisper {
                        Text("""
                            Todos corren en el iPhone. Parakeet y Whisper escriben cada frase al detectar una pausa. \
                            Los tamaños son los que publican sus autores.
                            """)
                    }
                }
            }
            Section {
                Slider(value: $settings.sensitivity, in: 0...1) {
                    Text("Sensibilidad")
                } minimumValueLabel: {
                    Image(systemName: "speaker.wave.1")
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3")
                }
                .accessibilityIdentifier("sensitivitySlider")
            } header: {
                Text("Detección de voz")
            } footer: {
                Text("""
                    Solo para Parakeet y Whisper, que escriben cada frase al detectar una pausa. \
                    Súbela si no detecta tu voz; bájala si el ruido corta o alarga las frases.
                    """)
            }
            Section {
                Picker("Silencio para enviar", selection: $settings.callPause) {
                    ForEach(SendPause.choices, id: \.self) { seconds in
                        Text(seconds == 0 ? String(localized: "Automático")
                             : String(localized: "\(seconds.formatted(.number.precision(.fractionLength(0...1)))) s")).tag(seconds)
                    }
                }
                .accessibilityIdentifier("callPausePicker")
            } header: {
                Text("Llamada")
            } footer: {
                Text("Lo que dices en una Llamada se envía tras este silencio. Automático espera 2 s con Apple y 1,3 s con Parakeet y Whisper, que ya esperan su propia pausa.")
            }
            Section {
                Toggle("Mostrar tiempo de respuesta", isOn: $settings.showLatency)
                    .accessibilityIdentifier("showLatencyToggle")
            } footer: {
                Text("Lo que tarda en llegar el texto final desde que paras de dictar.")
            }
        }
        .navigationTitle("Modelo de voz")
    }

    private func delete(_ model: SpeechModel) {
        if settings.model == model { settings.model = .apple }
        Task { await library.delete(model) }
    }
}

/// A model to pick, download or delete. Shared by the speech and polish model screens.
struct ModelRow<Model: DownloadableModel>: View {
    let model: Model
    let state: ModelState
    let size: Int64?
    let selected: Bool
    let select: () -> Void
    let download: () -> Void
    let cancel: () -> Void
    let delete: () -> Void
    @State private var confirmingDelete = false

    var body: some View {
        HStack {
            Button(action: select) {
                HStack {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading) {
                        Text(model.name)
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(state != .ready)
            Spacer()
            action
        }
        .accessibilityIdentifier("model-\(model.rawValue)")
        .confirmationDialog("¿Borrar \(model.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Borrar", role: .destructive, action: delete)
        } message: {
            Text("Libera \(sizeText ?? "su espacio"). Puedes volver a descargarlo cuando quieras.")
        }
    }

    private var sizeText: String? { size.map { $0.formatted(.byteCount(style: .file)) } }

    private var subtitle: String {
        if case .failed(let message) = state { return String(localized: "No se pudo descargar: \(message)") }
        if let sizeText { return String(localized: "Descargado, ocupa \(sizeText).") }
        return model.detail
    }

    @ViewBuilder private var action: some View {
        switch state {
        case .missing, .failed:
            Button("Descargar", systemImage: "arrow.down.circle", action: download)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("download-\(model.rawValue)")
        case .downloading(let fraction):
            HStack {
                ProgressView(value: fraction).frame(width: 60)
                Button("Cancelar", systemImage: "xmark.circle", action: cancel)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
        case .ready where !model.builtIn:
            Button("Borrar", systemImage: "trash") { confirmingDelete = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .tint(.red)
                .accessibilityIdentifier("delete-\(model.rawValue)")
        case .ready:
            EmptyView()
        }
    }
}
