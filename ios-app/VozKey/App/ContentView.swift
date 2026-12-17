import SwiftUI

enum Screen: Hashable { case settings, paste, history, targets, pad }

struct ContentView: View {
    @Environment(\.theme) private var theme
    let link: VozKeyLink
    let dictation: Dictation
    @State private var status = ""
    @State private var runner: CommandRunner
    @State private var correcting = false
    @State private var activity = DictationActivity()
    @State private var path: [Screen] = []

    init(link: VozKeyLink, dictation: Dictation) {
        self.link = link
        self.dictation = dictation
        _runner = State(initialValue: CommandRunner(link: link, dictation: dictation))
    }

    var body: some View {
        NavigationStack(path: $path) {
            main
                .navigationDestination(for: Screen.self) { screen in
                    switch screen {
                    case .settings:
                        SettingsView(store: ShortcutStore.shared, abbreviations: AbbreviationStore.shared,
                                      postProcessor: PostProcessor.shared, targets: link.targets)
                    case .paste: PasteView(link: link)
                    case .history: HistoryView(link: link, store: HistoryStore.shared)
                    case .targets: TargetsView(link: link)
                    case .pad: PadView(link: link, focus: activeFocus, store: PadStore.shared)
                    }
                }
                .toolbar {
                    // One menu on the left, so the target button on the right always fits.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button("Panel", systemImage: "square.grid.2x2") { path.append(.pad) }
                            Button("Pegar texto", systemImage: "doc.on.clipboard") { path.append(.paste) }
                            Button("Historial", systemImage: "clock.arrow.circlepath") { path.append(.history) }
                            Button("Ajustes", systemImage: "gearshape") { path.append(.settings) }
                        } label: {
                            Image(systemName: "line.3.horizontal")
                        }
                        .accessibilityLabel("Menú")
                        .accessibilityIdentifier("menuButton")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Panel", systemImage: "square.grid.2x2") { path.append(.pad) }
                            .accessibilityIdentifier("padButton")
                    }
                }
        }
    }

    private var main: some View {
        VStack(spacing: 16) {
            NavigationLink(value: Screen.targets) {
                StatusCard(
                    target: activeTarget,
                    link: linkLabel,
                    linked: link.state == .ready,
                    focus: activeFocus,
                    chat: runner.chatMode,
                    status: link.status
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Destino: \(activeTarget.name). Cambiar destino")
            .accessibilityIdentifier("targetsButton")

            ScrollView {
                Group {
                    if dictation.phase == .idle && runner.lastSent.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(theme.palette.tertiaryText)
                    } else {
                        Text(dictation.phase == .idle ? AttributedString(runner.lastSent) : VoiceCommand.highlighted(dictation.transcript))
                            .foregroundStyle(dictation.phase == .idle ? theme.palette.secondaryText : theme.palette.text)
                    }
                }
                .font(theme.fonts.transcript)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .accessibilityIdentifier("transcript")
            }
            .frame(maxHeight: .infinity)

            HStack {
                Text(status)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("status")
                Spacer()
                if dictation.phase == .idle, !runner.lastSent.isEmpty {
                    Button("Corregir", systemImage: "character.cursor.ibeam") { correcting = true }
                        .font(theme.fonts.caption)
                        .accessibilityIdentifier("correctButton")
                }
            }

            if dictation.phase != .listening {
                QuickLayoutMenu(controls: QuickControls.shared)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // A game pad around the mic: the cross and A/B run buttons from the panel.
            // While listening, B's place holds "close without sending".
            HStack(alignment: .center) {
                DPadView(controls: QuickControls.shared, pages: PadStore.shared.pages, run: runQuick)
                Spacer(minLength: 8)
                VKMicButton(listening: dictation.phase == .listening, action: toggle)
                    .disabled(dictation.phase == .preparing || dictation.phase == .finishing)
                    .accessibilityLabel(dictation.phase == .listening ? "Parar y enviar" : "Dictar")
                    .accessibilityIdentifier("micButton")
                Spacer(minLength: 8)
                if dictation.phase == .listening {
                    VKRoundButton(symbol: "xmark", action: cancel)
                        .accessibilityLabel("Cerrar sin enviar")
                        .accessibilityIdentifier("cancelButton")
                        .frame(width: 120)
                } else {
                    VStack(spacing: 8) {
                        FaceButton(slot: .a, controls: QuickControls.shared, pages: PadStore.shared.pages, run: runQuick)
                            .offset(x: 18)
                        FaceButton(slot: .b, controls: QuickControls.shared, pages: PadStore.shared.pages, run: runQuick)
                            .offset(x: -18)
                    }
                    .frame(width: 120)
                }
            }
        }
        .padding()
        .themedScreen()
        .onReceive(NotificationCenter.default.publisher(for: DictateRequest.notification)) { _ in startFromIntent() }
        .onAppear {
            dictation.onCommand = handle
            link.onStatus = pushToTalk
            startFromIntent()
        }
        .onChange(of: dictation.lastError) { _, error in
            guard let error else { return }
            status = error
            // The recognizer can fail mid-dictation: keep what was heard so far.
            if dictation.phase == .listening || dictation.phase == .finishing {
                HistoryStore.shared.mark(HistoryStore.shared.record(dictation.transcript), sent: false, error: error)
            }
        }
        .onChange(of: dictation.transcript) { _, text in activity.update(transcript: text) }
        .onChange(of: dictation.phase) { old, new in
            // Start failed (permissions, model): close the activity with the error.
            if old == .preparing, new == .idle {
                activity.end(success: false, message: dictation.lastError ?? "Error")
            }
        }
        .onChange(of: link.lastError) { _, error in if let error { status = error } }
        .onChange(of: activeFocus, initial: true) { _, app in FocusProfiles.shared.current = app }
        .onChange(of: link.focus, initial: true) { _, focus in runner.followChat(focus) }
        .onChange(of: activeTarget) { _, t in
            activity.setTarget(icon: t.icon, name: t.name, symbol: t.symbol)
            runner.needsSpace = false
        }
        .sheet(isPresented: $correcting) { CorrectionSheet(text: runner.lastSent) }
    }

    private var placeholder: String {
        switch link.state {
        case .ready: "Toca el micrófono y habla. Al final puedes decir «enviar», «intro» o un atajo."
        case .bluetoothOff: "Activa el Bluetooth para conectar con VozKey."
        case .searching, .connecting: "Enciende la placa VozKey. La app se conecta sola."
        }
    }

    private var linkLabel: String {
        switch link.state {
        case .bluetoothOff: "Bluetooth apagado"
        case .searching: "Buscando VozKey…"
        case .connecting: "Conectando…"
        case .ready: link.sending ? "Enviando…" : "VozKey conectado"
        }
    }

    /// Spoken commands while listening. Except "borrar", the text heard before the command is sent first.
    private func handle(_ commands: [VoiceCommand], _ text: String) {
        activity.update(transcript: "")
        if commands == [.clear] {
            status = "Borrado"
            activity.command("Borrado", symbol: "trash")
            return
        }
        Task {
            do {
                // The text goes where the first shortcut puts it, or else before any command.
                var pending = text
                if !commands.contains(where: { if case .shortcut = $0 { true } else { false } }), !pending.isEmpty {
                    try await runner.sendDictated(pending)
                    pending = ""
                }
                for command in commands {
                    if case .shortcut(let shortcut) = command {
                        try await runner.press(shortcut, text: pending)
                        pending = ""
                        status = shortcut.phrase
                        activity.command(shortcut.phrase, symbol: "command")
                    } else {
                        if !pending.isEmpty {
                            try await runner.sendDictated(pending)
                            pending = ""
                        }
                        try await run(command)
                    }
                }
            } catch {
                status = error.localizedDescription
            }
        }
    }

    /// App in focus on the active target (the first reporting one in broadcast).
    private var activeFocus: String? {
        guard let active = link.status?.activeTarget else { return nil }
        if active == VozKeyProtocol.broadcastTarget {
            return link.targets.lazy.compactMap { link.appInFront(slot: $0.id) }.first
        }
        return link.appInFront(slot: active)
    }

    private func run(_ command: VoiceCommand) async throws {
        let done = try await runner.run(command)
        switch command {
        case .stop:
            status = "Terminado"
            activity.end(success: true, message: status)
        case .send, .clear:
            status = "Enviado, sigo escuchando…"
            activity.command("Enviado", symbol: "paperplane.fill")
        case .key(let key):
            status = key == .enter ? "Intro" : "Escape"
            activity.command(status, symbol: key == .enter ? "return" : "escape")
        case .switchTo(let spoken):
            guard done else {
                status = "No encuentro el destino «\(spoken)»"
                return
            }
            status = "Destino: \(spoken)"
            activity.command(spoken, symbol: "arrow.left.arrow.right")
        case .shortcut:
            break // handled with its text in handle()
        }
    }

    private func runQuick(_ button: PadButton) {
        Task {
            do {
                try await PadRunner.run(button, link: link)
                status = button.title
            } catch {
                status = error.localizedDescription
            }
        }
    }

    /// Push to talk: the board's PTT bit starts dictation on press and sends on release.
    private func pushToTalk(_ raw: Data) {
        switch (PushToTalk.shared.statusChanged(raw), dictation.phase) {
        case (.start, .idle), (.stop, .listening): toggle()
        default: break
        }
    }

    /// Stops listening and keeps the text only in the history, marked as cancelled.
    private func cancel() {
        Task {
            let text = await dictation.stop()
            HistoryStore.shared.mark(HistoryStore.shared.record(text), sent: false, error: "Cancelado")
            status = "Cancelado"
            activity.end(success: false, message: status)
        }
    }

    private func startFromIntent() {
        guard DictateRequest.pending, dictation.phase == .idle else { return }
        DictateRequest.pending = false
        toggle()
    }

    private func toggle() {
        Task {
            switch dictation.phase {
            case .idle:
                status = "Escuchando…"
                let target = activeTarget
                activity.start(icon: target.icon, name: target.name, symbol: target.symbol)
                PostProcessor.shared.prewarm()
                await dictation.start()
            case .listening:
                let text = await dictation.stop()
                guard !text.isEmpty else {
                    status = "No se oyó nada"
                    activity.end(success: false, message: status)
                    return
                }
                activity.sending(text)
                do {
                    try await runner.sendDictated(text)
                    status = "Enviado"
                    activity.end(success: true, message: status)
                } catch {
                    status = error.localizedDescription
                    activity.end(success: false, message: status)
                }
            case .preparing, .finishing:
                break
            }
        }
    }
}

/// What the toolbar and the Live Activity show for the board's active target.
struct ActiveTargetDisplay: Equatable {
    var icon: String
    var name: String
    var symbol: String

    init(status: VozKeyProtocol.Status?, targets: [VozKeyProtocol.Target]) {
        guard let active = status?.activeTarget else {
            self.init(icon: "", name: "Sin destino", symbol: "keyboard")
            return
        }
        if active == VozKeyProtocol.broadcastTarget {
            self.init(icon: "", name: "Todos", symbol: "dot.radiowaves.left.and.right")
        } else if let t = targets.first(where: { $0.id == active }) {
            let base = t.name.isEmpty ? (t.isUSB ? "USB" : "Hueco \(t.id + 1)") : t.name
            self.init(icon: t.icon, name: base, symbol: t.isUSB ? "cable.connector" : "keyboard")
        } else {
            self.init(icon: "", name: "Sin destino", symbol: "keyboard")
        }
    }

    init(icon: String, name: String, symbol: String) {
        self.icon = icon
        self.name = name
        self.symbol = symbol
    }
}

extension ContentView {
    var activeTarget: ActiveTargetDisplay {
        ActiveTargetDisplay(status: link.status, targets: link.targets)
    }

}

extension VoiceCommand {
    /// `text` with abbreviations in yellow and the trailing command, if any, in the accent color.
    static func highlighted(_ text: String, abbreviations: [Abbreviation] = AbbreviationStore.shared.items)
        -> AttributedString {
        var out = AttributedString(text)
        func range(_ span: Range<Int>) -> Range<AttributedString.Index> {
            out.characters.index(out.startIndex, offsetBy: span.lowerBound)
                ..< out.characters.index(out.startIndex, offsetBy: span.upperBound)
        }
        for span in Abbreviation.spans(text, abbreviations) {
            out[range(span)].foregroundColor = .yellow
        }
        if let span = parseChain(text)?.span {
            out[range(span)].foregroundColor = .accentColor
            out[range(span)].inlinePresentationIntent = .stronglyEmphasized
        }
        return out
    }
}
