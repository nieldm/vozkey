import Foundation
import Observation
import UIKit

/// «hc»: talks to the Agentes that herdr-core keeps in Terminales de hc on the Mac and the
/// machines it groups, over SSH to `hc connect`. «Dile a <terminal> …» types to one, «para el
/// agente» stops the last one, «lee la respuesta» reads its last answer aloud, and while the app is
/// active it says when an Agente is done, blocked or failed.
@Observable
final class HcPlugin: VozKeyPlugin, ProvidesVoiceCommands, ClaimsDirectedMessages, ProvidesSettings, HoldsCalls, CreatesAgents {
    static let hostKey = StorageKey("host", default: "")
    static let userKey = StorageKey("user", default: "")
    static let portKey = StorageKey("port", default: 22)
    static let noticesKey = StorageKey("notices", default: HcNotices.attention)
    /// «Instrucciones para agentes nuevos»; empty: the default text in the app's language.
    static let instructionsKey = StorageKey("newAgentInstructions", default: "")
    static let preparesKey = StorageKey("newAgentPrepares", default: true)
    static let briefPromptKey = StorageKey("newAgentBriefPrompt", default: "")
    /// The folder the last new Agente started in on each machine, by its name; "" for the core.
    static let lastFoldersKey = StorageKey("newAgentFolders", default: [String: String]())
        .migrating(from: "newAgentFolder", as: String.self) { $0.isEmpty ? nil : ["": $0] }
    /// A notice repeated by the same Agente within this time is only shown.
    static let repeatWindow: Duration = .seconds(60)
    static let send: PluginActionID = "send"
    static let interrupt: PluginActionID = "interrupt"
    static let read: PluginActionID = "read"
    static let list: PluginActionID = "list"
    static let say: PluginActionID = "say"

    /// Opens a line stream to `hc connect`; SSH in the app, a fake in tests.
    typealias Connector = @MainActor (HcEndpoint, any SecretStore) async throws -> any HcLineStream

    let id: PluginID = "hc"
    let name = "hc (herdr-core)"
    let voiceCommands = [
        PluginVoiceCommand(action: interrupt, title: String(localized: "Parar el último Agente"),
                           spanish: ["para el agente"], english: ["stop the agent"]),
        PluginVoiceCommand(action: read, title: String(localized: "Leer su última respuesta"),
                           spanish: ["lee la respuesta"], english: ["read the answer"]),
        PluginVoiceCommand(action: list, title: String(localized: "Qué Agentes hay"),
                           spanish: ["qué agentes hay"], english: ["list the agents"]),
    ]

    var host = "" { didSet { context?.settings[Self.hostKey] = host.trimmingCharacters(in: .whitespaces); endpointChanged() } }
    var user = "" { didSet { context?.settings[Self.userKey] = user.trimmingCharacters(in: .whitespaces); endpointChanged() } }
    var port = 22 { didSet { context?.settings[Self.portKey] = port; endpointChanged() } }
    /// «Avisos hablados».
    var notices = HcNotices.attention { didSet { context?.settings[Self.noticesKey] = notices } }
    /// When each Agente last said each state, to say a repeat only once a minute.
    @ObservationIgnored private var spokenAt: [String: ContinuousClock.Instant] = [:]
    /// The Terminales de hc, kept current by the events while the app is active.
    /// Their tasks go into their chats as they change (`AgentChatStore.keepTask`).
    var terminals: [HcTerminal] = [] { didSet { terminals.forEach(chats.keepTask) } }
    /// The machines the core groups, as the last `terminal.list` or `machine.list` gave them.
    var machines: [HcMachine] = []
    /// The core's name: the Mac's hostname.
    private(set) var core = ""
    /// The connection as the settings screen shows it; `connection` adds «not configured».
    var phase: HcConnection = .idle
    /// «Probar conexión», «Copiar clave», «Olvidar huella» and saving a voice name.
    var testState: HcActionState = .idle
    var copyState: HcActionState = .idle
    var forgetState: HcActionState = .idle
    var voiceNameState: HcActionState = .idle
    /// «Nuevo agente».
    var createState: HcActionState = .idle
    var instructions = "" { didSet { context?.settings[Self.instructionsKey] = instructions } }
    /// The Pulir model puts a long task in order before the Agente starts. See `HcBrief`.
    var prepares = true { didSet { context?.settings[Self.preparesKey] = prepares } }
    /// What the model is told for it; empty uses the default.
    var briefPrompt = "" { didSet { context?.settings[Self.briefPromptKey] = briefPrompt } }
    var lastFolders: [String: String] = [:] { didSet { context?.settings[Self.lastFoldersKey] = lastFolders } }
    /// The terminal last spoken to, for «para el agente» and «lee la respuesta».
    private(set) var lastTerminal: String?
    /// The Llamada on now (`HcPlugin+Call`), and the terminal it calls.
    var call: PluginCall?
    @ObservationIgnored var callTerminal: String?
    /// The chats of the Agentes (`AgentChat`), and the ones followed now, by terminal address (`HcPlugin+Chats`).
    let chats: AgentChatStore
    @ObservationIgnored var follows: [String: HcFollow] = [:]
    /// The chats whose finished Agente is starting again, «Retomando…» (`HcPlugin+ChatCall`).
    var resuming: Set<AgentChat.ID> = []

    @ObservationIgnored private(set) var context: PluginContext?
    @ObservationIgnored private let connector: Connector
    @ObservationIgnored var rpc: HcClient?
    @ObservationIgnored private var events: HcClient?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(chats: AgentChatStore = .shared, connector: @escaping Connector = HcPlugin.ssh) {
        self.chats = chats
        self.connector = connector
    }

    func activate(context: PluginContext) {
        self.context = context
        host = context.settings[Self.hostKey]
        user = context.settings[Self.userKey]
        port = context.settings[Self.portKey]
        notices = context.settings[Self.noticesKey]
        instructions = context.settings[Self.instructionsKey]
        lastFolders = context.settings[Self.lastFoldersKey]
        prepares = context.settings[Self.preparesKey]
        briefPrompt = context.settings[Self.briefPromptKey]
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.listen() }
            },
            // In a Llamada the app keeps running in the background (the mic is on), locked too: the events go on,
            // and the other Agentes' notices reach Notification Center. Else iOS suspends it; it catches up on return.
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.call == nil { self?.stopListening() } }
            },
        ]
        if UIApplication.shared.applicationState == .active { listen() }
    }

    func deactivate() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopListening()
        stopFollowing()
        rpc?.close()
        rpc = nil
        context = nil
    }

    /// Another Mac: the last result no longer says anything about it.
    private func endpointChanged() {
        guard !testState.isRunning else { return }
        testState = .idle
        if case .failed = phase { phase = .idle }
    }

    var endpoint: HcEndpoint? {
        guard !host.isEmpty, !user.isEmpty else { return nil }
        return HcEndpoint(host: host, user: user, port: port)
    }

    /// The Agentes whose name is also a hueco's, by address, with that hueco.
    var clashes: [String: String] { HcSpeech.clashes(terminals, huecos: context?.huecoNames ?? []) }

    var english: Bool { context?.locale.language.languageCode == .english }

    /// The `authorized_keys` line of this iPhone's key; made the first time.
    var publicKey: String? {
        guard let secrets = context?.secrets, let key = try? HcKey.load(from: secrets) else { return nil }
        return HcKey.openSSH(key.publicKey)
    }

    func directedAction(_ words: String) -> (action: PluginActionID, args: PluginArgs)? {
        switch HcSpeech.request(words, terminals: terminals, english: english) {
        case .send(let terminal, let text): (Self.send, ["terminal": terminal, "text": text])
        case .interrupt(let terminal): (Self.interrupt, ["terminal": terminal])
        case .read(let terminal): (Self.read, ["terminal": terminal])
        case .refuse(let answer): (Self.say, ["text": answer])
        case nil: nil
        }
    }

    /// It returns at once: hc may take seconds to deliver, and the answer is said when it comes.
    func handle(_ action: PluginActionID, args: PluginArgs) async throws {
        guard let context else { return }
        if action == Self.say { return await answer(args["text"] ?? "") }
        let target = args["terminal"] ?? lastTerminal
        if action != Self.list {
            guard let target else { return await answer(english ? "Tell an agent something first" : "Primero dile algo a un Agente") }
            lastTerminal = target
        }
        Task {
            do {
                try await run(action, terminal: target ?? "", text: args["text"] ?? "")
            } catch {
                context.show(error.localizedDescription)
                await context.speak(error.localizedDescription)
            }
        }
    }

    private func run(_ action: PluginActionID, terminal: String, text: String) async throws {
        let found = terminals.first { $0.address == terminal }
        let name = found?.spokenName ?? terminal
        switch action {
        case Self.send:
            try await write(text, to: terminal)
            context?.show(english ? "Sent to \(name)" : "Enviado a \(name)")
        case Self.interrupt:
            let result: HcInterrupted = try await client().call("terminal.interrupt", HcParams.Terminal(terminal: terminal))
            let stopped = result.outcome == "stopped" || result.outcome == "exited"
            await answer(stopped ? (english ? "\(name) stopped" : "\(name) paró")
                                 : (english ? "\(name) did not stop" : "\(name) no paró"))
        case Self.read:
            let result: HcRead = try await client().call("terminal.read", HcParams.Read(terminal: terminal))
            let text = HcSpeech.lastAnswer(result.text)
            if text.isEmpty { return await answer(english ? "\(name) has said nothing" : "\(name) no ha dicho nada") }
            await answer(text, voice: found?.voice)
        case Self.list:
            let result: HcList = try await client().call("terminal.list", HcParams.Empty())
            terminals = result.terminals
            await answer(HcSpeech.agentList(result.terminals, core: core, english: english))
        default: break
        }
    }

    /// The connection for calls, opened and greeted with `hello` on first use.
    func client() async throws -> HcClient {
        if let rpc { return rpc }
        let client = try await open()
        rpc = client
        Task { [weak self] in
            for await _ in client.notifications {}
            if self?.rpc === client { self?.rpc = nil }
        }
        return client
    }

    private func open() async throws -> HcClient {
        guard let context, let endpoint else { throw HcError.notConfigured }
        let client = HcClient(stream: try await connector(endpoint, context.secrets))
        let hello: HcHello
        do {
            hello = try await client.call("hello", HcParams.Hello())
        } catch HcError.closed {
            throw HcError.hcNotFound
        }
        core = hello.core.name
        return client
    }

    /// Follows the terminals' changes and says the notices, on a connection of its own.
    func listen() {
        guard events == nil, endpoint != nil, context != nil else { return }
        if testState != .running { phase = .connecting }
        Task {
            do {
                let client = try await open()
                events = client
                // Before subscribing: then the connection carries only events.
                machines = (try? await client.call("machine.list", HcParams.Empty()) as HcMachines)?.machines ?? []
                let snapshot: HcSubscribed = try await client.call("events.subscribe", HcParams.Empty())
                terminals = snapshot.terminals
                phase = .connected(at: Date())
                // What the Agentes with a chat said meanwhile; the events wait in the stream.
                await catchUp()
                for await (method, params) in client.notifications where method == "event" {
                    guard let event = try? JSONDecoder().decode(HcEvent.self, from: params) else { continue }
                    await apply(event)
                }
            } catch {
                if testState != .running { phase = .failed(HcProblem.from(error)) }
            }
            events = nil
        }
    }

    func stopListening() {
        events?.close()
        events = nil
    }

    /// Keeps `terminals` current and says a new done, blocked or error.
    func apply(_ event: HcEvent) async {
        guard let index = terminals.firstIndex(where: { $0.address == event.terminal }) else {
            if event.type == "created" || event.type == "restarted" { await refresh() }
            return
        }
        switch event.type {
        case "status": await statusChanged(at: index, to: event)
        case "labels": if let labels = event.data?.labels { terminals[index].labels = labels }
        case "title": if let title = event.data?.title { terminals[index].title = title }
        case "finished", "lost", "removed":
            terminals[index].state = "finished"
            if event.terminal == callTerminal { await callEnded() }
            unfollow(event.terminal)
        default: break
        }
    }

    /// A new status: the Llamada's Agente updates the call; the others say done, blocked or error once.
    private func statusChanged(at index: Int, to event: HcEvent) async {
        let old = terminals[index].status?.state
        terminals[index].status = event.data?.status
        if event.terminal == callTerminal { return await callStatusChanged(from: old) }
        await chatStatusChanged(event.terminal, from: old)
        guard let status = event.data?.status, status.state != old,
              let notice = HcSpeech.notice(status, of: terminals[index].spokenName, english: english) else { return }
        context?.notify(notice, lastAnswer(of: terminals[index]) ?? notice, opens: event.terminal)
        guard shouldSpeak(event.terminal, state: status.state) else { return context?.show(notice) ?? () }
        await answer(notice)
    }

    /// A notice is said when no Llamada is on, «Avisos hablados» lets it (all, or only blocked and error),
    /// and the same Agente did not say the same state within `repeatWindow`.
    func shouldSpeak(_ terminal: String, state: String, now: ContinuousClock.Instant = .now) -> Bool {
        guard call == nil else { return false }
        switch notices {
        case .none: return false
        case .attention: guard ["blocked", "error"].contains(state) else { return false }
        case .all: break
        }
        let key = terminal + "|" + state
        if let last = spokenAt[key], now - last < Self.repeatWindow { return false }
        spokenAt[key] = now
        return true
    }

    func refresh() async {
        guard let list: HcList = try? await client().call("terminal.list", HcParams.Empty()) else { return }
        terminals = list.terminals
        machines = list.machines ?? machines
    }
}

extension HcPlugin {
    /// Shows and says `text`: in `voice` when they are an Agente's own words, else in the voice of «Respuesta hablada».
    func answer(_ text: String, voice: PluginVoice? = nil) async {
        context?.show(text)
        await context?.speak(text, voice: voice)
    }
}
