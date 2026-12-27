import SwiftUI

/// The Pasos of one list, run in order: add each type, edit it in place, reorder and delete.
struct PasosSection: View {
    let title: String
    @Binding var steps: [Paso]
    var pad = PadStore.shared
    @State private var copying = false

    var body: some View {
        Section {
            ForEach(steps.indices, id: \.self) { i in
                PasoRow(paso: $steps[i])
            }
            .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { steps.remove(atOffsets: $0) }
            Menu {
                Button("Teclas", systemImage: "keyboard") { steps.append(.keys([KeyCombo(modifiers: 0, key: HIDKey.code("Enter"))])) }
                Button("Texto fijo", systemImage: "character.textbox") { steps.append(.text("")) }
                Button("Texto dictado", systemImage: "text.bubble") { steps.append(.dictated) }
                    .disabled(steps.contains(.dictated))
                Button("Comando de voz", systemImage: "waveform") { steps.append(.command(.switchTo(""))) }
                Button("Espera", systemImage: "hourglass") { steps.append(.wait(seconds: 1)) }
                Button("Copiar desde un botón del pad", systemImage: "square.grid.2x2") { copying = true }
            } label: {
                Label("Añadir paso", systemImage: "plus")
            }
            .sheet(isPresented: $copying) {
                PadButtonPicker(pages: pad.pages) { steps.append(.pad($0.action)) }
            }
        } header: {
            Text(title)
        } footer: {
            Text("Se ejecutan en orden. Si uno falla, el atajo se para y lo anota en el Historial. Sin el paso de texto dictado, el texto va primero.")
        }
    }
}

/// One Paso, edited in place; keys open their own page.
private struct PasoRow: View {
    @Binding var paso: Paso

    var body: some View {
        switch paso {
        case .keys(let keys):
            NavigationLink {
                Form {
                    StepsSection(title: String(localized: "Teclas"), steps: Binding { keys } set: { paso = .keys($0) })
                }
                .navigationTitle("Teclas")
            } label: {
                Label(paso.display, systemImage: "keyboard").monospaced()
            }
        case .text(let text):
            Label {
                TextField("/w nombre ", text: Binding { text } set: { paso = .text($0) })
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .monospaced()
                    .accessibilityIdentifier("pasoText")
            } icon: {
                Image(systemName: "character.textbox")
            }
        case .dictated:
            Label("Texto dictado", systemImage: "text.bubble").foregroundStyle(.tint)
        case .pad(let action):
            Label(action.summary(), systemImage: "square.grid.2x2")
        case .command(let command):
            CommandPasoRow(command: command) { paso = .command($0) }
        case .wait(let seconds):
            Stepper(value: Binding { seconds } set: { paso = .wait(seconds: $0) }, in: 0.5...Paso.maxWait, step: 0.5) {
                Label("Esperar \(seconds.formatted()) s", systemImage: "hourglass")
            }
        }
    }
}

/// «cambiar a» with the Ordenador's name, Intro or Escape. Any other command shows its words.
private struct CommandPasoRow: View {
    let command: VoiceCommand
    let set: (VoiceCommand) -> Void

    private enum Kind: Hashable { case switchTo, enter, escape, other }

    private var kind: Binding<Kind> {
        Binding {
            switch command {
            case .switchTo: .switchTo
            case .key(.enter): .enter
            case .key(.escape): .escape
            default: .other
            }
        } set: { kind in
            switch kind {
            case .switchTo: set(.switchTo(""))
            case .enter: set(.key(.enter))
            case .escape: set(.key(.escape))
            case .other: break
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            Picker(selection: kind) {
                Text("Cambiar a").tag(Kind.switchTo)
                Text("Intro").tag(Kind.enter)
                Text("Escape").tag(Kind.escape)
                if kind.wrappedValue == .other { Text(command.phrase()).tag(Kind.other) }
            } label: {
                Label("Comando", systemImage: "waveform")
            }
            if case .switchTo(let spoken) = command {
                TextField("mac, hueco 2, todos", text: Binding { spoken } set: { set(.switchTo($0)) })
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("pasoTarget")
            }
        }
    }
}

/// The pad's buttons by page; the one touched is copied into a Paso.
private struct PadButtonPicker: View {
    let pages: [PadPage]
    let pick: (PadButton) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(pages) { page in
                    Section(page.name) {
                        ForEach(page.buttons) { button in
                            Button {
                                pick(button)
                                dismiss()
                            } label: {
                                Label { Text(button.title) } icon: { PadIcon(button.symbol) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Copiar un botón")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Cancelar") { dismiss() }
            }
        }
    }
}
