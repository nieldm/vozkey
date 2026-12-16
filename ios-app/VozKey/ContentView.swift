import SwiftUI

struct ContentView: View {
    let link: VozKeyLink
    let dictation: Dictation
    @State private var status = ""
    @State private var lastSent = ""
    @State private var correcting = false
    /// The last thing typed was dictated text, so the next text needs a space before it.
    @State private var needsSpace = false
    @State private var activity = DictationActivity()

    var body: some View {
        NavigationStack {
            main
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        NavigationLink {
                            ShortcutsView(store: ShortcutStore.shared, abbreviations: AbbreviationStore.shared,
                                          postProcessor: PostProcessor.shared, targets: link.targets)
                        } label: {
                            Image(systemName: "command")
                        }
                        .accessibilityLabel("Atajos y abreviaturas")
                        .accessibilityIdentifier("shortcutsButton")
                        NavigationLink {
                            PasteView(link: link)
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .accessibilityLabel("Pegar texto")
                        .accessibilityIdentifier("pasteButton")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            TargetsView(link: link)
                        } label: {
                            targetButtonLabel
                        }
                        .accessibilityLabel("Destinos: \(activeTarget.name)")
                        .accessibilityIdentifier("targetsButton")
                    }
                }
        }
    }

    private var main: some View {
        VStack(spacing: 24) {
            Label(linkLabel, systemImage: link.state == .ready ? "keyboard.fill" : "keyboard")
                .foregroundStyle(link.state == .ready ? .green : .secondary)
                .accessibilityIdentifier("linkState")

            if let boardStatus = link.status, boardStatus.pairingOpen || boardStatus.asleep {
                HStack(spacing: 12) {
                    if boardStatus.asleep {
                        Label("En reposo", systemImage: "moon.zzz.fill")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("asleep")
                    }
                    if boardStatus.pairingOpen {
                        PairingCountdown(status: boardStatus)
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
            }

            ScrollView {
                Text(dictation.phase == .idle ? AttributedString(lastSent) : VoiceCommand.highlighted(dictation.transcript))
                    .font(.title3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("transcript")
            }
            .frame(maxHeight: .infinity)

            if dictation.phase == .idle, !lastSent.isEmpty {
                Button("Corregir una palabra", systemImage: "character.cursor.ibeam") { correcting = true }
                    .font(.callout)
                    .accessibilityIdentifier("correctButton")
            }

            Text(status)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("status")

            Button(action: toggle) {
                Image(systemName: dictation.phase == .listening ? "stop.circle.fill" : "mic.circle.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(dictation.phase == .listening ? .red : .accentColor)
            }
            .disabled(dictation.phase == .preparing || dictation.phase == .finishing)
            .accessibilityLabel(dictation.phase == .listening ? "Parar y enviar" : "Dictar")
            .accessibilityIdentifier("micButton")
        }
        .padding()
        .onReceive(NotificationCenter.default.publisher(for: DictateRequest.notification)) { _ in startFromIntent() }
        .onAppear {
            dictation.onCommand = handle
            startFromIntent()
        }
        .onChange(of: dictation.lastError) { _, error in if let error { status = error } }
        .onChange(of: dictation.transcript) { _, text in activity.update(transcript: text) }
        .onChange(of: dictation.phase) { old, new in
            // Start failed (permissions, model): close the activity with the error.
            if old == .preparing, new == .idle {
                activity.end(success: false, message: dictation.lastError ?? "Error")
            }
        }
        .onChange(of: link.lastError) { _, error in if let error { status = error } }
        .onChange(of: activeTarget) { _, t in
            activity.setTarget(icon: t.icon, name: t.name, symbol: t.symbol)
            needsSpace = false
        }
        .sheet(isPresented: $correcting) { CorrectionSheet(text: lastSent) }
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
                if !text.isEmpty {
                    try await sendDictated(text)
                }
                for command in commands {
                    try await run(command)
                }
            } catch {
                status = error.localizedDescription
            }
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
                case .shortcut(let shortcut):
                    try await press(shortcut)
                    status = shortcut.phrase
                    activity.command(shortcut.phrase, symbol: "command")
                }
    }

    /// Dictated text goes out cleaned (if enabled) and with abbreviations expanded.
    private func sendDictated(_ text: String) async throws {
        let expanded = await PostProcessor.shared.process(text, abbreviations: AbbreviationStore.shared.items)
        lastSent = expanded
        try await link.send(text: (needsSpace && !activeChatMode ? " " : "") + expanded)
        needsSpace = true
    }

    /// One target: its variant, following the active selection (so a sleeping target wakes).
    /// Broadcast: each connected slot gets its own variant.
    private func press(_ shortcut: Shortcut) async throws {
        let active = link.status?.activeTarget ?? VozKeyProtocol.broadcastTarget
        guard active == VozKeyProtocol.broadcastTarget else {
            try await link.send(command: VozKeyProtocol.keyCombo(
                target: VozKeyProtocol.broadcastTarget, shortcut.steps(for: active)))
            return
        }
        for t in link.targets where !t.isUSB && t.connected {
            try await link.send(command: VozKeyProtocol.keyCombo(target: t.id, shortcut.steps(for: t.id)))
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

    var targetButtonLabel: some View {
        let t = activeTarget
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                if t.icon.isEmpty { Image(systemName: t.symbol) } else { Text(t.icon) }
                Text(t.name).lineLimit(1)
            }
            .frame(maxWidth: 180)
            if t.icon.isEmpty { Image(systemName: t.symbol) } else { Text(t.icon) }
        }
    }
}
