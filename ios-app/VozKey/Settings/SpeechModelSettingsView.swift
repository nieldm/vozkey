import SwiftUI

/// Pick the speech model, download or delete the local ones, and show or hide the response time.
struct SpeechModelSettingsView: View {
    @Bindable var settings = DictationSettings.shared
    var library = ModelLibrary.shared

    var body: some View {
        Form {
            Section {
                ForEach(SpeechModel.allCases) { model in
                    ModelRow(model: model, state: library.state(of: model), selected: settings.model == model,
                             select: { settings.model = model },
                             download: { library.download(model) },
                             cancel: { library.cancel(model) },
                             delete: { delete(model) })
                }
            } footer: {
                Text("Todos corren en el iPhone. Parakeet y Whisper escriben el texto al soltar, no mientras hablas.")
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
                Text("Solo para Parakeet y Whisper, que escriben cada frase al detectar una pausa. "
                     + "Súbela si no detecta tu voz; bájala si el ruido corta o alarga las frases.")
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

private struct ModelRow: View {
    let model: SpeechModel
    let state: ModelLibrary.State
    let selected: Bool
    let select: () -> Void
    let download: () -> Void
    let cancel: () -> Void
    let delete: () -> Void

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
        .swipeActions {
            if model != .apple, state == .ready {
                Button("Borrar", systemImage: "trash", role: .destructive, action: delete)
            }
        }
    }

    private var subtitle: String {
        if case .failed(let message) = state { return "No se pudo descargar: \(message)" }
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
        case .ready:
            EmptyView()
        }
    }
}
