import SwiftUI

/// The Llamada with a plugin (`HoldsCalls`) covers the main screen (see the `ContentView` extension below).
/// The Llamada: who is called and what it is doing, the conversation, what is being heard, the mic and Colgar.
struct CallView: View {
    @Environment(\.theme) private var theme
    let dictation: Dictation
    let toggle: () -> Void
    /// Stops the mic without sending, and keeps it off.
    let stop: () -> Void
    let hangUp: () -> Void
    var speaker = SystemSpeaker.shared
    /// The proposed command of the Ayudante runs.
    var runProposal: () -> Void = {}
    private var call: PluginCall? { PluginRegistry.shared.activeCall?.call }
    /// The plugin on the other side; nil in the Llamada with VozKey.
    private var plugin: (any HoldsCalls)? { PluginRegistry.shared.activeCall as? any HoldsCalls }
    private var ayudante: Ayudante? { (PluginRegistry.shared.activeCall as? AyudanteCall)?.ayudante }
    /// The answer open whole in a sheet.
    @State private var reading: CallLine?

    static let previewLines = 12
    /// Longer than the preview shows.
    static func isLong(_ text: String) -> Bool {
        text.count > 700 || text.split(separator: "\n", omittingEmptySubsequences: false).count > previewLines
    }

    var body: some View {
        GeometryReader { geo in
            let split = ScreenLayout.splitsCall(geo.size)
            let layout = split ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 16))
            layout {
                conversation
                controls
                    .frame(maxWidth: split ? 360 : ScreenLayout.controlsWidth)
            }
            .padding(.vertical)
            .readableColumn(width: split ? .infinity : ScreenLayout.readableWidth)
        }
        .sheet(item: $reading) { line in
            NavigationStack {
                ScrollView {
                    Text(line.detail ?? line.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(call?.title ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { reading = nil } }
                }
            }
            .accessibilityIdentifier("callAnswerSheet")
        }
        .themedScreen()
    }

    private var conversation: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Label(call?.title ?? "", systemImage: "phone.fill")
                    .font(theme.fonts.title)
                    .accessibilityIdentifier("callTitle")
                Text(call?.waiting == true ? String(localized: "Trabajando…") : call?.status ?? "")
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.palette.secondaryText)
                    .accessibilityIdentifier("callStatus")
                if let plugin {
                    Toggle("Resumir respuestas largas", isOn: Binding(
                        get: { call?.summarizes ?? true },
                        set: { plugin.setSummarizes($0) }))
                        .font(theme.fonts.caption)
                        .accessibilityIdentifier("callSummarize")
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(call?.lines ?? []) { line in
                            VStack(alignment: .leading, spacing: 6) {
                                // The answer, cut at `previewLines` («Ver más» opens it whole); when it was read
                                // as a summary, the summary below it.
                                Text(line.detail ?? line.text)
                                    .lineLimit(Self.previewLines)
                                if Self.isLong(line.detail ?? line.text) {
                                    Button("Ver más", systemImage: "arrow.up.left.and.arrow.down.right") { reading = line }
                                        .font(theme.fonts.caption)
                                        .accessibilityIdentifier("callSeeMore")
                                }
                                if line.detail != nil {
                                    Label(line.text, systemImage: "text.badge.checkmark")
                                        .font(theme.fonts.caption)
                                        .foregroundStyle(theme.palette.secondaryText)
                                        .accessibilityIdentifier("callSummary")
                                }
                                if line.detail != nil, line.id == call?.lines.last?.id {
                                    Button("Más detalle", systemImage: "text.alignleft") {
                                        Task { await plugin?.moreDetail() }
                                    }
                                    .font(theme.fonts.caption)
                                    .accessibilityIdentifier("callMoreDetail")
                                }
                            }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12)
                                    .fill(line.fromUser ? Color.accentColor.opacity(0.2) : theme.palette.secondaryText.opacity(0.15)))
                                .frame(maxWidth: .infinity, alignment: line.fromUser ? .trailing : .leading)
                                .id(line.id)
                        }
                    }
                }
                .onChange(of: call?.lines.last?.id) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            if let ayudante {
                if ayudante.running {
                    AyudanteRunCard(ayudante: ayudante)
                } else if let proposal = ayudante.pending, proposal.command != nil {
                    AyudanteCard(proposal: proposal, steps: ayudante.steps, run: runProposal) { ayudante.cancel() }
                }
            }
            if dictation.phase == .listening {
                Text(dictation.transcript.isEmpty ? String(localized: "Escuchando…") : dictation.transcript)
                    .foregroundStyle(theme.palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VKWaveform(levels: dictation.levels)
            }
            // Like the iPhone's call screen: round buttons with their label below, always in the same
            // places, and Colgar alone underneath.
            HStack(alignment: .top) {
                if dictation.phase == .listening {
                    CallButton("Parar", symbol: "mic.slash.fill", id: "callStop", action: stop)
                } else {
                    CallButton("Hablar", symbol: "mic.fill", id: "callMic", action: toggle)
                        .disabled(dictation.phase == .preparing || dictation.phase == .finishing)
                }
                Spacer()
                CallButton("Descartar", symbol: "delete.left", id: "callDiscard", action: dictation.discard)
                    .disabled(dictation.phase != .listening || dictation.transcript.isEmpty)
                Spacer()
                if speaker.speaking {
                    // Cortar: the answer stops and the Llamada listens again by itself.
                    CallButton("Cortar", symbol: "speaker.slash.fill", id: "callInterrupt", action: speaker.stop)
                } else {
                    CallButton("Publicar", symbol: "paperplane.fill", fill: .accentColor, id: "callSend", action: toggle)
                        .disabled(dictation.phase != .listening)
                }
            }
            .padding(.horizontal, 24)
            CallButton("Colgar", symbol: "phone.down.fill", fill: .red, id: "callHangUp", action: hangUp)
                .padding(.top, 8)
            Text(plugin == nil ? "Habla sin decir «VozKey»: al hacer una pausa se envía. Di «colgar» para terminar."
                 : "Al hacer una pausa se envía. Di «más detalle» para oír la respuesta entera y «colgar» para terminar.")
                .font(theme.fonts.caption)
                .foregroundStyle(theme.palette.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.top, 4)
        }
    }
}

/// The Llamada with a plugin (`HoldsCalls`): its screen covers the main one, every dictation goes to
/// it with no board command run, and «colgar» ends it.
extension ContentView {
    var inCall: Binding<Bool> {
        Binding(get: { PluginRegistry.shared.activeCall != nil },
                set: { if !$0 { PluginRegistry.shared.activeCall?.hangUp() } })
    }

    /// The words without a leading «VozKey»: «VozKey, llamar a Pedro» is the command, not a question.
    private static func unnamed(_ text: String) -> String { Ayudante.question(in: text) ?? text }

    /// «llamar a Pedro»: the first active plugin that knows the name opens the Llamada; nil when none does,
    /// and the text is dictation.
    func startCallBySpeech(_ text: String) async -> Bool? {
        guard let name = PluginCall.callee(in: Self.unnamed(text)) else { return nil }
        for case let plugin as any HoldsCalls in PluginRegistry.shared.activePlugins where await plugin.startCall(named: name) {
            _ = HistoryStore.shared.record(text)
            return true
        }
        return nil
    }

    /// «contratar agente en vozkey para …»: the first active plugin that makes Agentes makes it and calls it.
    func createAgentBySpeech(_ text: String) async -> Bool {
        for case let plugin as any CreatesAgents in PluginRegistry.shared.activePlugins where await plugin.createAgentBySpeech(Self.unnamed(text)) {
            _ = HistoryStore.shared.record(text)
            return true
        }
        return false
    }

    /// «llamar a Pedro» names someone an active plugin can call, and no Llamada is on.
    func canCallBySpeech(_ text: String) -> Bool {
        guard PluginRegistry.shared.activeCall == nil, let name = PluginCall.callee(in: Self.unnamed(text)) else { return false }
        return PluginRegistry.shared.activePlugins.contains { ($0 as? any HoldsCalls)?.canCall(named: name) == true }
    }

    /// «Parar» in a Llamada: the mic stops, what it held is dropped, and it stays off until «Hablar».
    func stopInCall() {
        callMicPaused = true
        Task { _ = await dictation.stop() }
    }

    func sayInCall(_ call: any TakesCalls, _ text: String) async -> Bool {
        if PluginCall.isHangUp(text) {
            _ = HistoryStore.shared.record(text)
            await endCall()
            return true
        }
        if call === AyudanteCall.shared {
            // «sí» or «no» to the command it proposed.
            if ayudante.pending?.command != nil, let yes = Ayudante.confirmation(text) {
                if yes { confirmAyudante() } else { ayudante.cancel() }
                return true
            }
            // «llamar a Pedro» passes the Llamada to Pedro.
            if await startCallBySpeech(text) == true {
                call.hangUp()
                return true
            }
        }
        _ = HistoryStore.shared.record(text)
        await call.say(text)
        return true
    }

    /// Colgar, by voice or with the button: nothing more is heard or said.
    func endCall() async {
        callMicPaused = false
        PluginRegistry.shared.activeCall?.hangUp()
        SystemSpeaker.shared.stop()
        if dictation.phase == .listening { _ = await dictation.stop() }
        status = String(localized: "Llamada terminada")
        activity.end(success: true, message: status)
        showKeyboard()
    }

    func wireAyudanteCall() {
        let call = AyudanteCall.shared
        PluginRegistry.shared.appCall = call
        call.answer = { await ask($0)?.answer }
        call.reply = { answer in
            activity.command(answer, symbol: "sparkles")
            await runner.replyInCall(answer) { if call.call != nil { await listenInCall() } }
        }
    }

    /// «VozKey, abre Safari»: the Llamada opens with that; «VozKey» alone opens it and listens.
    func callAyudante(_ question: String) async {
        callMicPaused = false
        AyudanteCall.shared.start()
        if question.isEmpty { await listenInCall() } else { await AyudanteCall.shared.say(question) }
    }

    /// A Llamada asks to listen: the mic starts if it is off.
    func listenInCall() async {
        if dictation.phase == .idle, !callMicPaused { toggle() }
    }
}

#if DEBUG
extension ContentView {
    /// Maestro: with `-VozKeyDemoPlugin` and `-VozKeyCallDemo`, the demo plugin is called at launch;
    /// with `-VozKeyHcDemo`, hc connects to `HcDemoCore`.
    func callDemo() {
        if ProcessInfo.processInfo.arguments.contains("-VozKeyAyudanteCallDemo"), AyudanteCall.shared.call == nil {
            AyudanteCall.shared.ayudante.model = DemoAyudanteModel()
            // The simulator's microphone permission would cover the screen.
            callMicPaused = true
            AyudanteCall.shared.start()
            Task { await AyudanteCall.shared.say("¿Cómo pulso intro?") }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-VozKeyHcDemo"), let hc = PluginRegistry.shared.plugin("hc") as? HcPlugin,
           hc.endpoint == nil {
            // hc on its demo core, connected, so «Contratar agente» shows; the simulator's mic permission would cover the call.
            callMicPaused = true
            PluginRegistry.shared.setActive(hc.id, true)
            hc.host = "demo"
            hc.user = "demo"
            Task { await hc.testConnection() }
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-VozKeyCallDemo"),
              let demo = PluginRegistry.shared.plugin("demo") as? DemoPlugin, demo.call == nil else { return }
        PluginRegistry.shared.setActive(demo.id, true)
        demo.startCall()
    }
}
#endif

/// A round button of the Llamada with its label below, as on the iPhone's call screen.
private struct CallButton: View {
    let title: LocalizedStringKey
    let symbol: String
    var fill: Color?
    let id: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ title: LocalizedStringKey, symbol: String, fill: Color? = nil, id: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.fill = fill
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(fill == nil ? Color.primary : .white)
                    .frame(width: 72, height: 72)
                    .background(Circle().fill(fill ?? Color.primary.opacity(0.14)))
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(CallPress())
        .accessibilityIdentifier(id)
    }
}

/// A slight dim and scale down while pressed.
private struct CallPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
