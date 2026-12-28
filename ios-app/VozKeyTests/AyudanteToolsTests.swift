import Foundation
import Testing
@testable import VozKey

/// Calls a fixed list of tools and then answers.
final class ScriptedToolModel: AyudanteModel {
    var unavailableReason: String?
    let usesTools = true
    let script: [(String, [String: String])]
    let answer: String
    private(set) var results: [String] = []
    private(set) var asked: [String] = []

    init(_ script: [(String, [String: String])], answer: String = "Listo") {
        self.script = script
        self.answer = answer
    }

    func reply(to question: String, instructions: String) async -> String? { nil }
    func reply(to question: String, instructions: String, tools: [AppTool],
               call: @escaping @MainActor @Sendable (String, [String: String]) async -> String) async throws -> String {
        asked.append(question)
        for (name, arguments) in script { results.append(await call(name, arguments)) }
        return answer
    }
}

struct AyudanteToolsTests {
    let board = FakeBoard()
    let history = HistoryStore(file: .temporaryDirectory.appending(path: "AyudanteToolsTests-\(UUID()).jsonl"))

    func toolbox(focus: String? = "Safari", chat: Bool = false) throws -> AyudanteToolbox {
        let targets = [try CommandRunnerTests.target(0, chat: chat, name: "Mac"), try CommandRunnerTests.target(1, name: "Deck"),
                       try CommandRunnerTests.target(2, connected: false, name: "Viejo")]
        let runner = CommandRunner(link: board, board: { (1, targets) }, stopDictation: { "" }, history: history, polish: { $0 })
        let cerrar = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: 0x14))
        let plugins = PluginRegistry(plugins: [], store: PluginStore(storage: InMemoryStorage()), storage: InMemoryStorage(),
                                     secrets: { _ in InMemorySecretStore() })
        let lexicon = CommandLexicon(phrases: VoiceCommandStore(storage: InMemoryStorage()).phrases(for: .spanish), grammars: [.spanish])
        let catalog = AyudanteCatalog.build(lexicon: lexicon, shortcuts: [cerrar], plugins: plugins, padButtons: [], targets: targets)
        return AyudanteToolbox(computers: .init(targets: { targets }, active: { 1 }, focus: { $0 == 0 ? focus : nil }, apps: { _ in nil }),
                               runner: runner, link: board, catalog: catalog, plugins: plugins, patience: .milliseconds(150))
    }

    func act(_ script: [(String, [String: String])], in box: AyudanteToolbox, say yes: Bool = true,
             time: Duration = .seconds(5)) async -> (AyudanteProposal?, ScriptedToolModel, Ayudante, [String]) {
        let model = ScriptedToolModel(script)
        let ayudante = Ayudante(model: model)
        var asked: [String] = []
        let proposal = await ayudante.act("haz algo", tools: box.tools(), english: false, history: history, time: time, confirm: { title in
            asked.append(title)
            Task { ayudante.confirmStep(yes) }
        })
        return (proposal, model, ayudante, asked)
    }

    @Test func textGoesToTheNamedComputerAndTheActiveOneComesBack() async throws {
        let (proposal, _, ayudante, asked) = await act([("type_text", ["text": "hola", "computer": "Mac", "app": "safari"])], in: try toolbox())
        #expect(board.sent == [.command(VozKeyProtocol.setTarget(0)), .text("hola"), .command(VozKeyProtocol.setTarget(1))])
        #expect(proposal?.answer == "Listo")
        #expect(asked.isEmpty)
        #expect(ayudante.steps.map(\.state) == [.done])
        #expect(history.items.first?.ayudante == true)
    }

    @Test func anotherAppInFrontTypesNothing() async throws {
        let (proposal, model, _, _) = await act([("type_text", ["text": "hola", "computer": "Mac", "app": "Notas"])], in: try toolbox())
        #expect(!board.sent.contains(.text("hola")))
        #expect(model.results.first?.hasPrefix("Error: Notas is not in front") == true)
        #expect(proposal?.answer == "Listo")
    }

    @Test(arguments: ["enter", "ctrl+j", "ctrl+m"])
    func enterAfterTypingAsks(_ keys: String) async throws {
        let script = [("type_text", ["text": "rm -r x"]), ("press_keys", ["keys": keys])]
        let (proposal, _, _, asked) = await act(script, in: try toolbox(), say: false)
        #expect(asked.count == 1)
        #expect(board.sent.filter { if case .command(let data) = $0 { data.first == 0x0D } else { false } }.isEmpty)
        #expect(proposal?.answer == "De acuerdo, no lo hago.")
    }

    @Test func enterAloneDoesNotAsk() async throws {
        let (_, _, _, asked) = await act([("press_keys", ["keys": "enter"])], in: try toolbox())
        #expect(asked.isEmpty)
        #expect(board.sent == [.command(VozKeyProtocol.keyCombo(target: 1, [KeyCombo(modifiers: 0, key: 0x28)]))])
    }

    @Test func lineBreaksAndChatsAskBecauseTheyPressEnter() async throws {
        #expect(await act([("type_text", ["text": "a\nb"])], in: try toolbox()).3.count == 1)
        #expect(await act([("type_text", ["text": "a", "computer": "Mac"])], in: try toolbox(chat: true)).3.count == 1)
    }

    @Test func aCommandOnTheComputerAlwaysAsks() async throws {
        #expect(await act([("run_on_computer", ["command": "Copia", "computer": "Mac"])], in: try toolbox()).3 == ["Ejecutar «Copia» en Mac"])
    }

    @Test func unknownComputersAreAMistakeTheModelCanFix() async throws {
        let script = [("press_keys", ["keys": "tab", "computer": "Mak"]), ("press_keys", ["keys": "tab", "computer": "Viejo"]),
                      ("press_keys", ["keys": "tab", "computer": "Mac"])]
        let (proposal, model, ayudante, _) = await act(script, in: try toolbox())
        #expect(model.results[0].contains("Connected: Mac, Deck"))
        #expect(model.results[1].contains("is not connected"))
        #expect(model.results[2] == "Pressed.")
        #expect(ayudante.steps.count == 1)
        #expect(proposal?.answer == "Listo")
    }

    @Test func withoutABoardToolsOnAComputerSayTheBoardIsMissing() async throws {
        board.hasBoard = false
        let script = [("type_text", ["text": "hola", "computer": "Mac"]), ("press_keys", ["keys": "enter"])]
        let (proposal, model, _, _) = await act(script, in: try toolbox())
        #expect(board.sent.isEmpty)
        #expect(model.results.allSatisfy { $0.hasPrefix("Error: the VozKey board is not connected") })
        #expect(proposal?.answer == "Listo")
    }

    @Test func itStopsAfterEightCalls() async throws {
        let (proposal, _, _, _) = await act(Array(repeating: ("press_keys", ["keys": "tab"]), count: 12), in: try toolbox())
        #expect(board.sent.count == 8)
        #expect(proposal?.answer.contains("8") == true)
    }

    @Test func aFailureEndsTheRequest() async throws {
        struct Broken: LocalizedError { var errorDescription: String? { "sin red" } }
        let tools = [AppTool(name: "a", description: "", step: { _ in "Hacer a" }, run: { _ in throw Broken() }),
                     AppTool(name: "b", description: "", step: { _ in "Hacer b" }, run: { _ in "ok" })]
        let ayudante = Ayudante(model: ScriptedToolModel([("a", [:]), ("b", [:])]))
        let proposal = await ayudante.act("x", tools: tools, english: false, history: history)
        #expect(proposal?.answer == "Falló «Hacer a»: sin red.")
        #expect(ayudante.steps.count == 1)
    }

    @Test func timeRunsOutAndStopStops() async throws {
        let slow = [AppTool(name: "a", description: "", step: { _ in "a" }, run: { _ in try await Task.sleep(for: .seconds(20)); return "" })]
        let late = await Ayudante(model: ScriptedToolModel([("a", [:])])).act("x", tools: slow, english: false, history: history,
                                                                             time: .milliseconds(300))
        #expect(late?.answer.hasPrefix("Se acabó el tiempo") == true)
        let ayudante = Ayudante(model: ScriptedToolModel([("a", [:])]))
        let stopped = await ayudante.act("x", tools: slow, english: false, history: history, onStep: { _ in Task { ayudante.stop() } })
        #expect(stopped?.answer == "Detenido.")
        #expect(!ayudante.running)
    }

    @Test func noAnswerToTheQuestionIsNo() async throws {
        let ayudante = Ayudante(model: ScriptedToolModel([("run_on_computer", ["command": "x"])]))
        let proposal = await ayudante.act("x", tools: try toolbox().tools(), english: false, history: history, confirmTime: .milliseconds(100))
        #expect(proposal?.answer == "De acuerdo, no lo hago.")
        #expect(board.sent.isEmpty)
    }

    @Test func theUsersShortcutsRunAndAreLogged() async throws {
        let (_, model, _, _) = await act([("run_command", ["id": "a1"]), ("run_command", ["id": "zz"])], in: try toolbox())
        #expect(model.results[0] == "Done.")
        #expect(model.results[1].hasPrefix("Error: id must be one of"))
        #expect(history.items.contains { $0.command?.isShortcut == true })
    }

    @Test func keysAreRead() {
        #expect(AyudanteToolbox.keys("cmd+shift+t enter") == [KeyCombo(modifiers: KeyCombo.gui | KeyCombo.shift, key: HIDKey.code("T")),
                                                              KeyCombo(modifiers: 0, key: 0x28)])
        #expect(AyudanteToolbox.keys("fn+x") == nil)
        #expect(AyudanteToolbox.keys("") == nil)
    }

    @Test func memoryLastsTwoMinutes() {
        var memory = AyudanteMemory()
        let start = Date.now
        memory.add("abre Safari", "Abierto", steps: [], now: start)
        #expect(memory.question("ciérralo", now: start + 60).contains("abre Safari"))
        #expect(memory.question("ciérralo", now: start + 121) == "ciérralo")
    }

    @Test func everyToolHasASchema() throws {
        for tool in try toolbox().tools() {
            #expect(throws: Never.self) {
                try ModelTool(name: tool.name, description: tool.description, parameters: tool.parameters) { _ in "" }
            }
        }
    }

    @Test func anExternalModelCallsToolsUntilItAnswers() async throws {
        var bodies: [[String: Any]] = []
        let replies = [
            #"{"choices":[{"message":{"content":null,"tool_calls":[{"id":"c1","type":"function","function":{"name":"open_app","arguments":"{\"app\":\"Safari\"}"}}]}}]}"#,
            #"{"choices":[{"message":{"content":"Safari está abierto."}}]}"#,
        ]
        let external = ExternalModel(storage: InMemoryStorage(), secrets: InMemorySecretStore()) { request in
            bodies.append(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:])
            return (Data(replies[bodies.count - 1].utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        external.address = "https://x.dev/v1"
        external.name = "m"
        var calls: [[String: String]] = []
        let answer = try await external.converse("abre Safari", instructions: "i", tools: try toolbox().tools()) { name, arguments in
            #expect(name == "open_app")
            calls.append(arguments)
            return "ok"
        }
        #expect(answer == "Safari está abierto.")
        #expect(calls == [["app": "Safari"]])
        let messages = bodies.last?["messages"] as? [[String: Any]] ?? []
        #expect(messages.map { $0["role"] as? String } == ["system", "user", "assistant", "tool"])
        #expect(messages.last?["tool_call_id"] as? String == "c1")
    }
}
