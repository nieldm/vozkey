import SwiftUI

enum Screen: Hashable {
    case settings, paste, history, targets, pad, boardLog, llavero, chats
    case chat(ChatRef)
}

struct ContentView: View {
    @Environment(\.theme) var theme
    @Environment(\.scenePhase) private var scenePhase
    let link: any BoardLink
    let dictation: Dictation
    @State var status = ""
    @State var runner: CommandRunner
    @State private var correcting = false
    @State private var intentSwitch = TargetSwitch()
    @State var activity = DictationActivity()
    @State private var path: [Screen] = []
    @State private var showingMando = false
    @State private var writing = false
    @State var ayudante = Ayudante.shared
    @State var clearUndo = ClearUndo()
    /// «Parar» in a Llamada: the mic stays off, also after an answer, until «Hablar».
    @State var callMicPaused = false

    init(link: any BoardLink, dictation: Dictation) {
        self.link = link
        self.dictation = dictation
        _runner = State(initialValue: CommandRunner(link: link, dictation: dictation))
    }

    var body: some View {
        GeometryReader { geo in
            // «Llamadas» takes the whole width, for its chat beside the list.
            let panel = ScreenLayout.showsPanel(width: geo.size.width) && !path.contains(.chats)
            // Always the same stack, so folding an iPhone Duo or resizing a window keeps the open screen.
            HStack(spacing: 0) {
                dictationStack(panel: panel)
                    .frame(width: panel ? ScreenLayout.dictationWidth(in: geo.size.width) : nil)
                if panel {
                    Divider().ignoresSafeArea()
                    NavigationStack { PadView(link: link, store: PadStore.shared, runner: runner) }
                }
            }
            .onChange(of: panel) { _, panel in if panel { path.removeAll { $0 == .pad } } }
        }
        .background(theme.palette.background.ignoresSafeArea())
        // A tapped notice from an Agente opens its chat in «Llamadas».
        .onChange(of: NoticePoster.shared.tappedAgent, initial: true) { _, address in
            guard let address else { return }
            // Its saved chat, which is there before hc connects; else the live terminal once it does.
            let chat = AgentChatStore.shared.chats.last { $0.address == address }
            path = [.chats, .chat(.agent(chat.map { .chat($0.id) } ?? .terminal(address)))]
            NoticePoster.shared.tappedAgent = nil
        }
    }

    /// The main screen and what opens from it. With the `panel` beside it, nothing here opens the panel.
    private func dictationStack(panel: Bool) -> some View {
        NavigationStack(path: $path) {
            main
                .navigationDestination(for: Screen.self) { screen in
                    switch screen {
                    case .settings:
                        SettingsView(store: ShortcutStore.shared, abbreviations: AbbreviationStore.shared,
                                      postProcessor: PostProcessor.shared, targets: link.targets, link: link)
                    case .paste: PasteView(link: link)
                    case .history:
                        HistoryView(link: link, store: HistoryStore.shared) { command, target in
                            try await runner.inOrder { try await runner.perform([command], text: "", to: target) }
                        }
                    case .targets: TargetsView(link: link)
                    case .pad: PadView(link: link, store: PadStore.shared, runner: runner)
                    case .boardLog: SimulatedBoardView(link: link)
                    case .llavero: LlaveroView(store: CredentialStore.shared, runner: CredentialRunner(runner: runner))
                    case .chats, .chat: chatsScreen(screen)
                    }
                }
                .toolbar {
                    // One menu on the left, so the target button on the right always fits.
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            if !panel {
                                Button("Panel", systemImage: "square.grid.2x2") { path.append(.pad) }
                            }
                            Button("Mando", systemImage: "gamecontroller") { showingMando = true }
                            Button("Pegar texto", systemImage: "doc.on.clipboard") { path.append(.paste) }
                            Button("Historial", systemImage: "clock.arrow.circlepath") { path.append(.history) }
                            Button("Llavero", systemImage: "key") { path.append(.llavero) }
                            if link.simulated {
                                Button("Registro", systemImage: "list.bullet.rectangle") { path.append(.boardLog) }
                            }
                            Button("Ajustes", systemImage: "gearshape") { path.append(.settings) }
                        } label: {
                            Image(systemName: "line.3.horizontal")
                        }
                        .accessibilityLabel("Menú")
                        .accessibilityIdentifier("menuButton")
                    }
                    trailingItems(panel: panel)
                }
        }
    }

    @ToolbarContentBuilder private func trailingItems(panel: Bool) -> some ToolbarContent {
        // «Llamadas»: VozKey's chat is always there, hc or not.
        ToolbarItem(placement: .topBarTrailing) { ChatsButton(hc: activeHc, vozkey: AyudanteCall.shared.chat) { path.append(.chats) } }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Escribir", systemImage: "square.and.pencil") { writing = true }
                .accessibilityIdentifier("writeButton")
        }
        if !panel {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Panel", systemImage: "square.grid.2x2") { path.append(.pad) }
                    .accessibilityIdentifier("padButton")
            }
        }
    }

    private var hc: HcPlugin? { PluginRegistry.shared.plugin("hc") as? HcPlugin }

    /// «Llamadas» and one chat, pushed from it. VozKey's Llamar opens its Llamada listening, like «VozKey» alone.
    @ViewBuilder private func chatsScreen(_ screen: Screen) -> some View {
        switch screen {
        case .chat(.vozkey): VozKeyChatView(call: .shared) { Task { await callAyudante("") } }
        case .chat(.agent(let ref)): if let hc { AgentChatView(hc: hc, ref: ref) }
        default: AgentChatsView(hc: activeHc, path: $path) { Task { await callAyudante("") } }
        }
    }

    /// hc while it is on: its Agentes and their chats go in «Llamadas».
    private var activeHc: HcPlugin? {
        guard let hc, PluginRegistry.shared.isActive(hc.id) else { return nil }
        return hc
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

            TranscriptView(idle: dictation.phase == .idle, transcript: dictation.transcript,
                           history: HistoryStore.shared.items, placeholder: placeholder, targets: link.targets)
                .frame(maxHeight: .infinity)

            if ayudante.running {
                AyudanteRunCard(ayudante: ayudante)
            } else if let proposal = ayudante.pending {
                AyudanteCard(proposal: proposal, steps: ayudante.steps, run: confirmAyudante) { ayudante.cancel() }
            }

            HStack {
                statusLine
                Spacer()
                if dictation.phase == .idle { LatencyLabel(latency: dictation.lastLatency) }
                if dictation.phase == .idle, !runner.lastSent.isEmpty {
                    Button("Corregir", systemImage: "character.cursor.ibeam") { correcting = true }
                        .font(theme.fonts.caption)
                        .accessibilityIdentifier("correctButton")
                }
            }

            if dictation.phase == .listening {
                VKWaveform(levels: dictation.levels)
            } else {
                QuickLayoutMenu(controls: QuickControls.shared)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            MicPadView(phase: dictation.phase, link: link, processing: runner.polishing, run: runQuick, toggle: toggle, cancel: cancel,
                       discard: discardHeard, canDiscard: !dictation.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .frame(maxWidth: ScreenLayout.controlsWidth)
        }
        .padding(.vertical)
        .readableColumn()
        .themedScreen()
        .onReceive(NotificationCenter.default.publisher(for: DictateRequest.notification)) { _ in startFromIntent() }
        .onAppear {
            if dictation.phase == .idle { activity.endStale() }
            dictation.onCommand = handle
            // «sí» or «no» to a step of the Ayudante runs at once, like «llamar a Pedro».
            dictation.opensCall = { canCallBySpeech($0) || (ayudante.asking != nil && Ayudante.confirmation($0) != nil) }
            // A Llamada is a conversation: being quiet for a moment is enough to send.
            dictation.pauseSends = { PluginRegistry.shared.activeCall != nil }
            dictation.onPause = { handle([], $0) }
            dictation.onSound = {
                activity.update(transcript: dictation.transcript)
                activity.hear(dictation.levels)
                let target = activeTarget
                activity.setTarget(icon: target.icon, name: target.name, symbol: target.symbol)
            }
            link.onStatus = pushToTalk
            wireAyudanteCall()
            PluginRegistry.shared.outputs = runner.pluginOutputs(show: { status = $0 }, listen: listenInCall)
            #if DEBUG
            // Maestro: como si Siri lo hubiera pedido.
            if ProcessInfo.processInfo.arguments.contains("-VozKeyDictateRequest") { DictateRequest.pending = .init(target: nil) }
            #endif
            startFromIntent()
            #if DEBUG
            clearDemo()
            callDemo()
            if ProcessInfo.processInfo.arguments.contains("-VozKeyAyudanteDemo"), !DemoAyudanteModel.asked {
                DemoAyudanteModel.asked = true
                Task { await answerOnCard("¿Cómo pulso intro?") }
            }
            #endif
        }
        .onChange(of: dictation.lastError) { _, error in
            guard let error else { return }
            status = error
            // The recognizer can fail mid-dictation: keep what was heard so far.
            if dictation.phase == .listening || dictation.phase == .finishing {
                HistoryStore.shared.mark(HistoryStore.shared.record(dictation.transcript), sent: false, error: error)
            }
        }
        .onChange(of: dictation.phase) { old, new in
            // Start failed (permissions, model): close the activity with the error.
            if new == .listening { status = Self.listening }
            if old == .preparing, new == .idle {
                activity.end(success: false, message: dictation.lastError ?? "Error")
            }
        }
        .onChange(of: link.lastError) { _, error in if let error { status = error.localizedDescription } }
        .onChange(of: activeFocus, initial: true) { _, app in FocusProfiles.shared.current = app }
        .onChange(of: link.focus, initial: true) { _, focus in runner.followChat(focus) }
        .onChange(of: link.targets, initial: true) { _, targets in
            guard !targets.isEmpty, VoiceTargets.save(VoiceTarget.list(from: targets)) else { return }
            VozKeyShortcuts.updateAppShortcutParameters()
        }
        .onChange(of: activeTarget) { _, t in
            activity.setTarget(icon: t.icon, name: t.name, symbol: t.symbol)
            runner.needsSpace = false
            MandoRunner.shared.releaseAll(link: link)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { MandoRunner.shared.releaseAll(link: link) }
        }
        .sheet(isPresented: $correcting) { CorrectionSheet(text: runner.lastSent) }
        .sheet(isPresented: $writing) {
            WriteSheet(link: link, phase: dictation.phase, status: status, toggle: toggle)
        }
        .fullScreenCover(isPresented: $showingMando) { MandoView(link: link) }
        .fullScreenCover(isPresented: inCall) {
            CallView(dictation: dictation, toggle: { callMicPaused = false; toggle() }, stop: stopInCall,
                     hangUp: { Task { await endCall() } }, runProposal: confirmAyudante)
        }
    }

    private var placeholder: String {
        switch link.state {
        case .ready: String(localized: "Toca el micrófono y habla. Haz una pausa y di «publicar», «intro» o un atajo; «VozKey descartar» vale sin pausa.")
        case .bluetoothOff:
            String(localized: "Toca el micrófono y habla: lo dictado se copia. Para teclearlo en un Ordenador, activa el Bluetooth y enciende la placa.")
        case .searching, .connecting:
            String(localized: "Toca el micrófono y habla: lo dictado se copia. Para teclearlo en un Ordenador, enciende la placa; la app se conecta sola.")
        }
    }

    private var linkLabel: String {
        switch link.state {
        // Connecting to a known board waits for it as long as it is off, so it says the same as no board at all.
        case .bluetoothOff, .searching, .connecting: String(localized: "Sin placa · lo dictado se copia")
        case .ready where runner.polishing: String(localized: "Procesando…")
        case .ready where link.sending: String(localized: "Enviando…")
        case .ready where link.simulated: String(localized: "Placa simulada")
        case .ready where link.onNetworkMac: String(localized: "Mac por la red")
        case .ready: String(localized: "VozKey conectado")
        }
    }

    /// Sends `text` and runs `commands`. A leading «dile a <objetivo>» sends both to that target and
    /// leaves the active one alone. False when nothing went out: an unknown target, no text or an error.
    @discardableResult
    func dispatch(_ commands: [VoiceCommand], _ text: String) async -> Bool {
        if ayudante.running {
            if ayudante.asking != nil, let yes = Ayudante.confirmation(text) {
                ayudante.confirmStep(yes)
                return true
            }
            if commands.contains(.stop) {
                ayudante.stop()
                return true
            }
        }
        if let call = PluginRegistry.shared.activeCall { return await sayInCall(call, text) }
        // «llamar a Pedro», said alone or ended with «publicar», «intro» or «parar».
        if commands.allSatisfy({ [.send, .stop, .key(.enter)].contains($0) }), let started = await startCallBySpeech(text) {
            return started
        }
        if commands.allSatisfy({ [.send, .stop, .key(.enter)].contains($0) }), await createAgentBySpeech(text) { return true }
        // The Ayudante's card is up: «sí» runs its command and «no» closes it.
        if ayudante.pending != nil, let yes = Ayudante.confirmation(text) {
            if yes { confirmAyudante() } else { ayudante.cancel() }
            return true
        }
        if let question = Ayudante.question(in: text) {
            await askAyudante(question, text)
            return true
        }
        var message = text
        var target: UInt8?
        if let words = VoiceCommand.agentWords(text) {
            guard let claim = PluginRegistry.shared.claimDirected(words) else {
                return refuse(text, String(localized: "No encuentro ese Agente"))
            }
            return await performPlugin(claim.id, claim.action, claim.args, text)
        }
        if let directed = VoiceCommand.directed(text, targets: link.targets) {
            if directed.target == nil, let words = VoiceCommand.directedWords(text),
               let claim = PluginRegistry.shared.claimDirected(words) {
                return await performPlugin(claim.id, claim.action, claim.args, text)
            }
            guard let id = directed.target else { return refuse(text, String(localized: "No encuentro el destino «\(directed.spoken)»")) }
            guard !directed.message.isEmpty else { return refuse(text, String(localized: "Falta el texto para «\(directed.spoken)»")) }
            message = directed.message
            target = id
        }
        do {
            try await runner.inOrder {
                try await runner.perform(commands, text: message, to: target) { report($0, done: $1) }
            }
            return true
        } catch {
            status = error.localizedDescription
            activity.command(status, symbol: "exclamationmark.triangle.fill")
            return false
        }
    }

    /// A «dile a» that a plugin took: a Terminal de hc rather than a hueco.
    private func performPlugin(_ id: PluginID, _ action: PluginActionID, _ args: PluginArgs, _ text: String) async -> Bool {
        if case .failed(let reason) = await PluginRegistry.shared.perform(id, action, args: args) { return refuse(text, reason) }
        _ = HistoryStore.shared.record(text)
        return true
    }

    /// Keeps the dictation in the history, unsent with `reason`, so it can be corrected and sent again.
    private func refuse(_ text: String, _ reason: String) -> Bool {
        HistoryStore.shared.mark(HistoryStore.shared.record(text), sent: false, error: reason)
        status = reason
        return false
    }

    /// App in focus on the active target (the first reporting one in broadcast).
    private var activeFocus: String? { link.activeFocus }

    /// The status for a command that ran; `done` is false for a «cambiar a» that named no target.
    private func report(_ command: VoiceCommand, done: Bool) {
        switch command {
        case .stop:
            status = String(localized: "Terminado")
            activity.end(success: true, message: status)
            showKeyboard()
        case .undo:
            status = command.doneMessage
        case _ where !done && command.needsBoard && !runner.link.hasBoard:
            status = CommandRunner.boardMissing(command)
        case .send, .clear:
            let sent = runner.link.hasBoard
            status = sent ? String(localized: "Enviado, sigo escuchando…") : String(localized: "Copiado, sigo escuchando…")
            activity.command(sent ? String(localized: "Enviado") : String(localized: "Copiado"), symbol: sent ? "paperplane.fill" : "doc.on.clipboard")
        case .key(let key):
            status = key == .enter ? String(localized: "Intro") : String(localized: "Escape")
            activity.command(status, symbol: key == .enter ? "return" : "escape")
        case .switchTo(let spoken):
            guard done else {
                status = String(localized: "No encuentro el destino «\(spoken)»")
                return
            }
            status = String(localized: "Destino: \(spoken)")
            activity.command(spoken, symbol: "arrow.left.arrow.right")
        case .shortcut(let shortcut):
            status = shortcut.phrase
            activity.command(shortcut.phrase, symbol: "command")
        case .plugin:
            status = command.phrase()
            activity.command(status, symbol: "puzzlepiece.extension")
        }
    }

    private func runQuick(_ button: PadButton) {
        Task {
            do {
                try await PadRunner.run(button, link: link, runner: runner)
                // A plugin shows its own answer on the status line.
                if button.plugin == nil { status = button.title }
            } catch {
                status = error.localizedDescription
            }
        }
    }

}

extension ContentView {
    /// Siri o el control: elige el hueco pedido, si lo hay y no es el activo, y graba.
    func startFromIntent() {
        guard DictateRequest.pending != nil, dictation.phase == .idle, let request = DictateRequest.take() else { return }
        Task {
            if let id = request.target, link.status != nil, link.status?.activeTarget != id {
                await intentSwitch.choose(id, link: link) {
                    TargetSwitch.Board(active: link.status?.activeTarget,
                                       connected: link.targets.first { $0.id == id }?.connected)
                }
            }
            toggle()
        }
    }

    static let listening = String(localized: "Escuchando…")

    /// Push to talk: the board's PTT bit starts dictation on press and sends on release.
    private func pushToTalk(_ raw: Data) {
        switch (PushToTalk.shared.statusChanged(raw), dictation.phase) {
        case (.start, .idle), (.stop, .listening): toggle()
        default: break
        }
    }

    /// The bin by the mic: like «VozKey descartar», drops what was heard, keeps listening and can be undone.
    func discardHeard() {
        let text = dictation.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dictation.discard()
        handle([.clear], text)
    }

    /// Stops listening and keeps the text only in the history, marked as cancelled.
    private func cancel() {
        Task {
            let text = await dictation.stop()
            HistoryStore.shared.mark(HistoryStore.shared.record(text), sent: false, error: String(localized: "Cancelado"))
            status = String(localized: "Cancelado")
            activity.end(success: false, message: status)
            showKeyboard()
        }
    }

    /// Nothing is listening any more, so the iPhone gets its keyboard back. In a Llamada the mic
    /// stops at every turn, and there is nothing to type.
    func showKeyboard() {
        guard dictation.phase == .idle, !link.simulated, PluginRegistry.shared.activeCall == nil else { return }
        Task { await OnScreenKeyboard.shared.show(target: link.status?.activeTarget, link: link) }
    }

    func toggle() {
        Task {
            switch dictation.phase {
            case .idle:
                let model = DictationSettings.shared.model
                status = model == .apple ? String(localized: "Preparando…") : String(localized: "Cargando \(model.name)…")
                let target = activeTarget
                activity.start(icon: target.icon, name: target.name, symbol: target.symbol)
                PostProcessor.shared.prewarm()
                Task { _ = await ayudante.model.wake() }
                await dictation.start()
                // onChange misses an error equal to the last one, so show a failed start here.
                if dictation.phase == .idle, let error = dictation.lastError {
                    status = error
                    activity.end(success: false, message: error)
                }
            case .listening:
                let text = await dictation.stop()
                defer { showKeyboard() }
                guard !text.isEmpty else {
                    // A command already took the text. Keep the status it set (an error, a missing target),
                    // unless it has not set one yet.
                    if let command = dictation.lastCommand {
                        if status == Self.listening { status = command.doneMessage }
                        activity.end(success: true, message: command.doneMessage)
                        return
                    }
                    status = String(localized: "No se oyó nada")
                    activity.end(success: false, message: status)
                    return
                }
                activity.sending(text)
                let copies = runner.copies
                if await dispatch([], text) {
                    status = runner.copies > copies ? String(localized: "Copiado") : String(localized: "Enviado")
                    activity.end(success: true, message: status)
                } else {
                    activity.end(success: false, message: status)
                }
            case .preparing, .finishing:
                break
            }
        }
    }

    var activeTarget: ActiveTargetDisplay {
        ActiveTargetDisplay(status: link.status, targets: link.targets)
    }
}

extension ContentView {
    /// «VozKey, …»: opens a Llamada with it, or answers on the card (Ajustes, or with another sheet open).
    func askAyudante(_ question: String, _ text: String) async {
        _ = HistoryStore.shared.record(Ayudante.named(text))
        guard !ayudante.running else {
            status = String(localized: "Sigo con lo anterior")
            return
        }
        guard AyudanteSettings.shared.opensCall, !writing, !showingMando, !correcting else { return await answerOnCard(question) }
        await callAyudante(question)
    }

    /// Dictation stops so the mic does not hear the answer, which is said and shown on the card.
    /// If it was listening («VozKey, … publicar»), it listens again after the answer, for «sí» or «no».
    private func answerOnCard(_ question: String) async {
        let wasListening = dictation.phase == .listening
        let proposal = await ask(question)
        await quiet()
        status = "VozKey"
        guard let answer = proposal?.answer else { return }
        guard wasListening else { return VoiceRouter.shared.speak(answer, rate: 1) }
        activity.command(answer, symbol: "sparkles")
        Task {
            await VoiceRouter.shared.speakToEnd(answer, rate: 1)
            if dictation.phase == .idle, !ayudante.running { toggle() }
        }
    }

    /// The Ayudante does what is asked; with a model that uses no tools, it answers and may propose a command.
    /// Not `aloud` (written in its chat), a step that needs a «sí» only asks on its card.
    func ask(_ question: String, aloud: Bool = true) async -> AyudanteProposal? {
        let question = Ayudante.request(question)
        let english = DictationSettings.shared.language.promptsInEnglish
        let catalog = AyudanteCatalog.build(lexicon: .current, shortcuts: ShortcutStore.shared.active(focus: FocusProfiles.shared.current),
                                            plugins: .shared, padButtons: PadStore.shared.pages.flatMap(\.buttons), targets: link.targets)
        if let asleep = await ayudante.wake(onWait: {
            status = String(localized: "Despertando el modelo…")
            activity.command(status, symbol: "moon.zzz")
        }) {
            return asleep
        }
        status = String(localized: "VozKey está pensando…")
        activity.command(status, symbol: "sparkles")
        let toolbox = AyudanteToolbox(computers: .init(link: link), runner: runner, link: link, catalog: catalog, plugins: .shared)
        // The mic stays on meanwhile, for «parar».
        var proposal = await ayudante.act(question, tools: toolbox.tools(), english: english, confirm: aloud ? askToConfirm : { _ in }, onStep: { step in
            status = step.title
            activity.command(step.title, symbol: step.symbol)
        })
        // Hanging up ended it: nothing else is asked.
        if proposal == nil, !Task.isCancelled {
            proposal = await ayudante.ask(question, catalog: catalog, english: english)
        }
        return proposal
    }

    /// A step that needs a «sí»: it is said, and then the mic listens for the answer.
    private func askToConfirm(_ title: String) {
        activity.command(title, symbol: "questionmark.circle")
        Task {
            await quiet()
            await VoiceRouter.shared.speakToEnd("¿\(title)?", rate: 1)
            if ayudante.asking != nil, dictation.phase == .idle, !callMicPaused { toggle() }
        }
    }

    /// Stops the mic before something is said. What it had heard is kept in the Historial, unsent.
    private func quiet() async {
        guard dictation.phase == .listening else { return }
        let held = await dictation.stop()
        HistoryStore.shared.mark(HistoryStore.shared.record(held), sent: false, error: String(localized: "Sin enviar"))
    }

    /// Ejecutar: the proposed command runs like a spoken one, so it goes to the Historial.
    func confirmAyudante() {
        Task {
            do {
                try await ayudante.confirm { command in
                    try await runner.inOrder { try await runner.perform([command], text: "") { report($0, done: $1) } }
                }
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
