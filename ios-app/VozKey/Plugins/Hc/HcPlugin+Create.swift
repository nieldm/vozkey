import Foundation

/// «Nuevo agente» and «contratar agente en vozkey para …»: `claude` in a new terminal of the Mac, with a
/// person's name, the instructions that tell it so, and the task as its first message.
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

    /// The Mac's folders where Agentes run, the last one used first.
    var folders: [String] {
        var seen: Set<String> = []
        let all = [lastFolder] + terminals.filter { $0.state == "live" && $0.machine == nil }.compactMap(\.cwd)
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Starts the Agente in `folder` and returns its terminal. A name taken meanwhile is tried with another.
    @discardableResult
    func createAgent(in folder: String?, task: String) async throws -> HcTerminal {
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
                let params = HcParams.Run(argv: Self.claudeArgv(prompt: prompt, task: task),
                                          cwd: folder, name: HcNewAgent.slug(name), labels: ["voz": name, "origen": "vozkey"])
                do {
                    let terminal: HcTerminal = try await client().call("terminal.run", params)
                    if let folder { lastFolder = folder }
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

    /// «contratar agente en vozkey para revisar el issue 67»: makes it and calls it. False when the text asks for no Agente.
    func createAgentBySpeech(_ text: String) async -> Bool {
        switch HcNewAgent.request(text, folders: folders) {
        case nil: return false
        case .unknownFolder(let said):
            await answer(english ? "I don't know the folder \(said)" : "No conozco la carpeta \(said)")
        case .create(let folder, let task):
            do {
                let task = await firstMessage(for: task)
                let terminal = try await createAgent(in: folder ?? folders.first, task: task)
                await startCall(terminal.address)
                guard !task.isEmpty else { return true }
                call?.lines.append(CallLine(fromUser: true, text: task))
                call?.waiting = true
                pollWhileWorking(terminal.address)
            } catch {
                await answer(error.localizedDescription)
            }
        }
        return true
    }
}
