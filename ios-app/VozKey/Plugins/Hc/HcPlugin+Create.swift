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
    /// machine's home) and returns its terminal. A name taken meanwhile is tried with another.
    @discardableResult
    func createAgent(on machine: String? = nil, in folder: String?, task: String) async throws -> HcTerminal {
        createState = .running
        do {
            let taken = Set(terminals.filter { $0.state == "live" }.flatMap { HcSpeech.names(of: $0) })
            var tried: Set<String> = []
            while true {
                guard let name = HcNewAgent.pick(avoiding: taken.union(tried)) else { throw HcError.rpc(kind: "name_taken", message: "") }
                tried.insert(HcSpeech.fold(name))
                let prompt = HcNewAgent.instructions(instructionsText, name: name,
                                                     language: HcNewAgent.languageName(context?.locale ?? .current))
                let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
                let argv = machine == nil ? Self.claudeArgv(prompt: prompt, task: task) : Self.remoteClaudeArgv(prompt: prompt, task: task)
                let params = HcParams.Run(argv: argv, on: machine, cwd: folder, name: HcNewAgent.slug(name),
                                          labels: ["voz": name, "origen": "vozkey"])
                do {
                    let terminal: HcTerminal = try await client().call("terminal.run", params)
                    if let folder { lastFolders[machine ?? ""] = folder }
                    if !terminals.contains(where: { $0.address == terminal.address }) { terminals.append(terminal) }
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

    /// `claude` through a login zsh: the core's own PATH lacks Homebrew's, where `claude` usually is.
    /// The prompt and the task go as `$1` and `$2`, so nothing in them is read by the shell.
    static func claudeArgv(prompt: String, task: String) -> [String] {
        ["/bin/zsh", "-l", "-c", #"exec claude --append-system-prompt "$1""# + (task.isEmpty ? "" : #" "$2""#), "zsh", prompt]
            + (task.isEmpty ? [] : [task])
    }

    /// `claude` on another machine, through the user's own shell there (bash, zsh…), login and
    /// interactive: that is where its PATH gets `claude` (`~/.local/bin` from `.zshrc`, `.bashrc`). Oh My Zsh
    /// would otherwise ask about updating first. The prompt and the task go as arguments all the way down.
    static func remoteClaudeArgv(prompt: String, task: String) -> [String] {
        ["/bin/sh", "-c", #"DISABLE_AUTO_UPDATE=true exec "${SHELL:-/bin/sh}" -l -i -c 'exec claude --append-system-prompt "$@"' sh "$@""#,
         "sh", prompt] + (task.isEmpty ? [] : [task])
    }

    /// «Crear» in «Nuevo agente» and «contratar agente …»: starts the Agente, calls it and waits for its greeting,
    /// and the task's answers after it. `created` runs once it started, before the Llamada: the sheet closes then.
    func hire(on machine: String?, in folder: String?, task: String, created: () -> Void = {}) async throws {
        let task = await firstMessage(for: task)
        let terminal = try await createAgent(on: machine, in: folder, task: HcNewAgent.greeting(then: task, english: english))
        created()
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
