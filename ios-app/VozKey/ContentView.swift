import SwiftUI

enum Screen: Hashable { case shortcuts, paste, history, pushToTalk }

struct ContentView: View {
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
                    case .shortcuts:
                        ShortcutsView(store: ShortcutStore.shared, abbreviations: AbbreviationStore.shared,
                                      postProcessor: PostProcessor.shared, targets: link.targets)
                    case .paste: PasteView(link: link)
                    case .history: HistoryView(link: link, store: HistoryStore.shared)
                    case .pushToTalk: PushToTalkView()
                    }
                }
                .toolbar {
                    // One menu on the left, so the target button on the right always fits.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button("Atajos y abreviaturas", systemImage: "command") { path.append(.shortcuts) }
                            Button("Pegar texto", systemImage: "doc.on.clipboard") { path.append(.paste) }
                            Button("Historial", systemImage: "clock.arrow.circlepath") { path.append(.history) }
                            Button("Push to talk", systemImage: "hand.tap") { path.append(.pushToTalk) }
                        } label: {
                            Image(systemName: "line.3.horizontal")
                        }
                        .accessibilityLabel("Menú")
                        .accessibilityIdentifier("menuButton")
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

            if let app = activeFocus {
                Label(app, systemImage: "macwindow")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("activeFocus")
            }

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

            if dictation.phase == .listening {
                Button("Cerrar sin enviar", systemImage: "xmark.circle", role: .destructive, action: cancel)
                    .accessibilityIdentifier("cancelButton")
            }
        }
        .padding()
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
            return link.targets.lazy.compactMap { link.focus[$0.id] }.first
        }
        return link.focus[active]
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

    /// Push-to-talk prototype: a `status` notification starts or stops dictation.
    private func pushToTalk(_ raw: Data) {
        let ptt = PushToTalk.shared
        let action = ptt.statusChanged(raw)
        let phase = dictation.phase
        guard action == .toggle || (action == .start && phase == .idle) || (action == .stop && phase == .listening)
        else { return }
        let wasIdle = phase == .idle
        toggle()
        guard wasIdle else { ptt.record("stop requested"); return }
        Task {
            for _ in 0..<50 where dictation.phase == .preparing { try? await Task.sleep(for: .milliseconds(100)) }
            ptt.record("start -> \(dictation.phase) \(dictation.lastError ?? "")")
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
