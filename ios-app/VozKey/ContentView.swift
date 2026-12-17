import SwiftUI

enum Screen: Hashable { case settings, paste, history, targets, pad }

struct ContentView: View {
    @Environment(\.theme) private var theme
    let link: VozKeyLink
    let dictation: Dictation
    @State private var status = ""
    @State private var lastSent = ""
    @State private var correcting = false
    /// The last thing typed was dictated text, so the next text needs a space before it.
    @State private var needsSpace = false
    @State private var activity = DictationActivity()
    @State private var path: [Screen] = []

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
                    chat: activeChatMode,
                    status: link.status
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Destino: \(activeTarget.name). Cambiar destino")
            .accessibilityIdentifier("targetsButton")

            ScrollView {
                Group {
                    if dictation.phase == .idle && lastSent.isEmpty {
                        Text(placeholder)
                            .foregroundStyle(theme.palette.tertiaryText)
                    } else {
                        Text(dictation.phase == .idle ? AttributedString(lastSent) : VoiceCommand.highlighted(dictation.transcript))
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
                if dictation.phase == .idle, !lastSent.isEmpty {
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
        .onChange(of: link.focus, initial: true) { _, focus in followChat(focus) }
        .onChange(of: activeTarget) { _, t in
            activity.setTarget(icon: t.icon, name: t.name, symbol: t.symbol)
            needsSpace = false
        }
        .sheet(isPresented: $correcting) { CorrectionSheet(text: lastSent) }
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
                    try await sendDictated(pending)
                    pending = ""
                }
                for command in commands {
                    if case .shortcut(let shortcut) = command {
                        try await press(shortcut, text: pending)
                        pending = ""
                        status = shortcut.phrase
                        activity.command(shortcut.phrase, symbol: "command")
                    } else {
                        if !pending.isEmpty {
                            try await sendDictated(pending)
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

    /// Auto chat: each slot whose client reports an app gets chat mode on for a chat app
    /// (WoW), off for any other. Slots with no report are left as the user set them.
    private func followChat(_ focus: [UInt8: String]) {
        guard FocusProfiles.shared.autoChat else { return }
        for (slot, app) in focus {
            let want = FocusProfiles.shared.wantsChat(app)
            guard let t = link.targets.first(where: { $0.id == slot }), t.chat != want else { continue }
            Task { try? await link.send(command: VozKeyProtocol.setChatMode(slot: slot, want)) }
        }
    }

    /// Chat mode wraps every message in Enter, so messages never run together there.
    private var activeChatMode: Bool {
        guard let id = link.status?.activeTarget else { return false }
        return link.targets.first { $0.id == id }?.chat ?? false
    }

    private func run(_ command: VoiceCommand) async throws {
        if command != .send { needsSpace = false } // a key, shortcut or switch breaks the run of text
                switch command {
                case .stop:
                    let rest = await dictation.stop()
                    if !rest.isEmpty {
                        try await sendDictated(rest)
                    }
                    status = "Terminado"
                    activity.end(success: true, message: status)
                case .send, .clear:
                    status = "Enviado, sigo escuchando…"
                    activity.command("Enviado", symbol: "paperplane.fill")
                case .key(let key):
                    try await link.send(key: key)
                    status = key == .enter ? "Intro" : "Escape"
                    activity.command(status, symbol: key == .enter ? "return" : "escape")
                case .switchTo(let spoken):
                    guard let id = VoiceCommand.resolve(spoken, in: link.targets) else {
                        status = "No encuentro el destino «\(spoken)»"
                        return
                    }
                    try await link.send(command: VozKeyProtocol.setTarget(id))
                    status = "Destino: \(spoken)"
                    activity.command(spoken, symbol: "arrow.left.arrow.right")
                case .shortcut:
                    break // handled with its text in handle()
                }
    }

    /// Dictated text goes out cleaned (if enabled) and with abbreviations expanded.
    /// The raw dictation is saved to the history first, so a failure never loses it.
    private func sendDictated(_ text: String) async throws {
        let entry = HistoryStore.shared.record(text)
        do {
            let expanded = await PostProcessor.shared.process(text, abbreviations: AbbreviationStore.shared.items)
            lastSent = expanded
            try await link.send(text: (needsSpace && !activeChatMode ? " " : "") + expanded)
            needsSpace = true
            HistoryStore.shared.mark(entry, sent: true)
        } catch {
            HistoryStore.shared.mark(entry, sent: false, error: error.localizedDescription)
            throw error
        }
    }

    /// One target: its variant, following the active selection (so a sleeping target wakes).
    /// Broadcast: each connected slot gets its own variant.
    private func press(_ shortcut: Shortcut, text: String) async throws {
        let active = link.status?.activeTarget ?? VozKeyProtocol.broadcastTarget
        let slots = link.targets.filter { !$0.isUSB && $0.connected }.map(\.id)
        let plan = Shortcut.segments(shortcut.steps(for: active == VozKeyProtocol.broadcastTarget ? 0xFF : active))
        for (i, segment) in plan.enumerated() {
            switch segment {
            case .text:
                if !text.isEmpty { try await sendDictated(text) }
            case .fixed(let fixed):
                // Typed as written: no post-processing, abbreviations or automatic space.
                if !fixed.isEmpty { try await link.send(text: fixed) }
                needsSpace = false
            case .keys(let keys):
                needsSpace = false
                guard active == VozKeyProtocol.broadcastTarget else {
                    try await link.send(command: VozKeyProtocol.keyCombo(target: VozKeyProtocol.broadcastTarget, keys))
                    continue
                }
                // Broadcast: each slot gets the matching run of its own variant, when it has one.
                for slot in slots {
                    let own = Shortcut.segments(shortcut.steps(for: slot))
                    let mine = own.count == plan.count ? own[i] : segment
                    if case .keys(let k) = mine {
                        try await link.send(command: VozKeyProtocol.keyCombo(target: slot, k))
                    }
                }
            }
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
                    try await sendDictated(text)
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
