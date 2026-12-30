import Foundation

/// «Nuevo agente» and «contratar agente en vozkey para …»: `claude` in a new terminal of the Mac or of a
/// machine it groups, with a person's name, the instructions that tell it so, and the task as its first message.
extension HcPlugin {
    /// The instructions new Agentes get: the saved ones, else the default in the app's language.
    var instructionsText: String {
        instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? defaultInstructions : instructions
    }

    var defaultInstructions: String { english ? HcNewAgent.englishInstructions : HcNewAgent.spanishInstructions }
    var defaultBriefPrompt: String { english ? HcBrief.englishPrompt : HcBrief.spanishPrompt }

    /// The Agente's first message for `task`: in order when it is long, as said otherwise or when the model fails.
    func firstMessage(for task: String) async -> String {
        let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard prepares, HcBrief.needsModel(task) else { return task }
        createState = .running
        context?.show(english ? "Preparing the brief…" : "Preparando el encargo…")
        let prompt = briefPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultBriefPrompt : briefPrompt
        return HcBrief.message(await context?.prepare(task, instructions: prompt), task: task, english: english)
    }

    /// The connected machines besides the core, by name, where an Agente can start too.
    var remotes: [String] { machines.filter { $0.state == "connected" }.map(\.name) }

    /// The folders of `machine` (nil: the core) where Agentes run there, the last one used first.
    func folders(on machine: String?) -> [String] {
        var seen: Set<String> = []
        let live = terminals.filter { $0.state == "live" && $0.machine == machine }.compactMap(\.cwd)
        return ([lastFolders[machine ?? "", default: ""]] + live).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Starts the Agente on `machine` (nil: the core) in `folder` (nil: the core's own folder, or the
    /// machine's home) and returns its terminal. A name taken meanwhile is tried with another. Its chat
    /// starts now with its Claude Code session id, to resume it once it finished.
    @discardableResult
    func createAgent(on machine: String? = nil, in folder: String?, task: String) async throws -> HcTerminal {
        createState = .running
        do {
            let taken = Set(terminals.filter { $0.state == "live" }.flatMap { HcSpeech.names(of: $0) })
            var tried: Set<String> = []
            let session = UUID().uuidString.lowercased()
            while true {
                guard let name = HcNewAgent.pick(avoiding: taken.union(tried)) else { throw HcError.rpc(kind: "name_taken", message: "") }
                tried.insert(HcSpeech.fold(name))
                let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
                let arguments = ["--session-id", session, "--append-system-prompt", agentInstructions(name)] + (task.isEmpty ? [] : [task])
                let params = HcParams.Run(argv: Self.claudeArgv(arguments, on: machine), on: machine, cwd: folder,
                                          name: HcNewAgent.slug(name), labels: ["voz": name, "origen": "vozkey"])
                do {
                    let terminal: HcTerminal = try await client().call("terminal.run", params)
                    if let folder { lastFolders[machine ?? ""] = folder }
                    if !terminals.contains(where: { $0.address == terminal.address }) { terminals.append(terminal) }
                    chats.claim(terminal) { chat in
                        chat.sessionID = session
                        chat.folder = terminal.cwd ?? folder
                        chat.name = name
                    }
                    createState = .done
                    return terminal
                } catch HcError.rpc(kind: "name_taken", _) {
                    continue
                }
            }
        } catch {
            createState = .failed(HcProblem.from(error))
            throw error
        }
    }

    /// The instructions for the Agente called `name`, in the app's language.
    func agentInstructions(_ name: String) -> String {
        HcNewAgent.instructions(instructionsText, name: name, language: HcNewAgent.languageName(context?.locale ?? .current))
    }

    /// `claude` with `arguments` on `machine` (nil: the core). The arguments go as `"$@"` all the way
    /// down, so nothing in them is read by a shell.
    static func claudeArgv(_ arguments: [String], on machine: String?) -> [String] {
        machine == nil ? claudeArgv(arguments) : remoteClaudeArgv(arguments)
    }

    /// `claude` through a login zsh: the core's own PATH lacks Homebrew's, where `claude` usually is.
    static func claudeArgv(_ arguments: [String]) -> [String] {
        ["/bin/zsh", "-l", "-c", #"exec claude "$@""#, "zsh"] + arguments
    }

    /// `claude` on another machine, through the user's own shell there (bash, zsh…), login and
    /// interactive: that is where its PATH gets `claude` (`~/.local/bin` from `.zshrc`, `.bashrc`). Oh My Zsh
    /// would otherwise ask about updating first.
    static func remoteClaudeArgv(_ arguments: [String]) -> [String] {
        ["/bin/sh", "-c", #"DISABLE_AUTO_UPDATE=true exec "${SHELL:-/bin/sh}" -l -i -c 'exec claude "$@"' sh "$@""#, "sh"] + arguments
    }

    /// «Crear» in «Nuevo agente» and «contratar agente …»: starts the Agente, calls it and waits for its greeting,
    /// and the task's answers after it. `created` runs with its address once it started, before the Llamada: the sheet
    /// closes then, and «Llamadas» opens its chat.
    func hire(on machine: String?, in folder: String?, task: String, created: (String) -> Void = { _ in }) async throws {
        let task = await firstMessage(for: task)
        let terminal = try await createAgent(on: machine, in: folder, task: HcNewAgent.greeting(then: task, english: english))
        created(terminal.address)
        await startCall(terminal.address)
        if !task.isEmpty { keep(CallLine(fromUser: true, text: task)) }
        call?.waiting = true
        guard let chat = follows[terminal.address]?.chat else { return }
        expect(terminal.address, chat: chat)
        // A new screen: whatever it shows is its answer.
        chats.update(chat) { $0.mark = "" }
        pollWhileWorking(terminal.address)
    }

    /// «contratar agente en vozkey para revisar el issue 67»: makes it and calls it. False when the text asks for no Agente.
    func createAgentBySpeech(_ text: String) async -> Bool {
        let machines = [HcNewAgent.Machine(name: nil, folders: folders(on: nil))]
            + remotes.map { HcNewAgent.Machine(name: $0, folders: folders(on: $0)) }
        switch HcNewAgent.request(text, machines: machines) {
        case nil: return false
        case .unknownFolder(let said):
            await answer(english ? "I don't know the folder \(said)" : "No conozco la carpeta \(said)")
        case .create(let machine, let folder, let task):
            do {
                try await hire(on: machine, in: folder ?? folders(on: machine).first, task: task)
            } catch {
                await answer(error.localizedDescription)
            }
        }
        return true
    }
}
