import Foundation
import Testing
@testable import VozKey

final class FakeAyudanteModel: AyudanteModel {
    var unavailableReason: String?
    var reply: String?
    private(set) var asked: [(question: String, instructions: String)] = []
    var isAwake = true
    var wakes = true
    private(set) var woken = 0

    func wake() async -> Bool {
        woken += 1
        isAwake = wakes
        return wakes
    }

    init(reply: String?, unavailable: String? = nil) {
        self.reply = reply
        unavailableReason = unavailable
    }

    func reply(to question: String, instructions: String) async -> String? {
        asked.append((question, instructions))
        return reply
    }
}

struct AyudanteTests {
    let storage = InMemoryStorage()
    let lexicon = CommandLexicon(phrases: VoiceCommandStore(storage: InMemoryStorage()).phrases(for: .spanish), grammars: [.spanish])
    let cerrar = Shortcut(phrase: "cerrar app", steps: [.keys([KeyCombo(modifiers: KeyCombo.gui, key: 0x14)])])

    func registry() -> PluginRegistry {
        let r = PluginRegistry(plugins: [SpotifyPlugin()], store: PluginStore(storage: storage), storage: storage,
                               secrets: { _ in InMemorySecretStore() })
        r.setActive("spotify", true)
        return r
    }

    func catalog() throws -> AyudanteCatalog {
        AyudanteCatalog.build(lexicon: lexicon, shortcuts: [cerrar], plugins: registry(), padButtons: PadButton.defaults,
                              targets: [try CommandRunnerTests.target(0, name: "Mac"), try CommandRunnerTests.target(1)])
    }

    // MARK: Trigger

    @Test func anAwakeModelIsNotWoken() async {
        let model = FakeAyudanteModel(reply: nil)
        var waited = false
        #expect(await Ayudante(model: model).wake { waited = true } == nil)
        #expect(!waited && model.woken == 0)
    }

    @Test func aSleepingModelIsWokenBeforeTheQuestion() async {
        let model = FakeAyudanteModel(reply: nil)
        model.isAwake = false
        var waited = false
        #expect(await Ayudante(model: model).wake { waited = true } == nil)
        #expect(waited && model.woken == 1)
    }

    @Test func aModelThatDoesNotWakeSaysSoOnTheCard() async {
        let model = FakeAyudanteModel(reply: nil)
        model.isAwake = false
        model.wakes = false
        let ayudante = Ayudante(model: model)
        let proposal = await ayudante.wake()
        #expect(proposal?.answer == String(localized: "El modelo no contesta. ¿Está encendido su servidor?"))
        #expect(ayudante.pending == proposal)
    }

    @Test(arguments: ["VozKey, ¿cómo pongo música?", "voz key cómo pongo música", "Boskey, cómo pongo música",
                      "voskey cómo pongo música", "Voz qui, cómo pongo música", "vozkey: cómo pongo música",
                      "Bosque cómo pongo música"])
    func theNameAndItsMishearingsAsk(_ text: String) {
        #expect(Ayudante.question(in: text, lexicon: lexicon).map { VoiceCommand.fold($0).hasPrefix("como pongo musica") } == true)
    }

    @Test func theEditedPhrasesAreTheTrigger() {
        let store = VoiceCommandStore(storage: InMemoryStorage())
        store.phrases[.helper] = ["oye ordenador"]
        let edited = CommandLexicon(phrases: store.phrases(for: .spanish), grammars: [.spanish])
        #expect(Ayudante.question(in: "Oye ordenador, ¿qué hora es?", lexicon: edited) == "¿qué hora es?")
        #expect(Ayudante.question(in: "VozKey, ¿qué hora es?", lexicon: edited) == nil)
        store.reset()
        #expect(store.phrases[.helper] == Ayudante.defaultNames)
    }

    @Test func helperIsABuiltinButNeverProposed() throws {
        #expect(BuiltinCommand.helper.command == nil)
        let c = try catalog()
        #expect(!c.phrasesOnly.contains { $0.title == BuiltinCommand.helper.name })
        #expect(!c.entries.contains { $0.id == "helper" })
    }

    // A model that saw «procesa <pregunta>» answered every question with «Di «procesa» y tu pregunta».
    @Test func thePromptDoesNotOfferTheWaysToAskIt() throws {
        let c = try catalog()
        #expect(!c.phrasesOnly.contains { $0.title == BuiltinCommand.ask.name })
        let prompt = c.instructions(for: "¿qué modelo usas?", english: false)
        #expect(!prompt.contains("procesa"))
        #expect(prompt.contains("Si no es sobre la app, contéstala tú"))
    }

    @Test func aLeadingProcesaIsTheSameQuestion() {
        #expect(Ayudante.request("procesa qué modelo estás utilizando.", lexicon: lexicon) == "qué modelo estás utilizando")
        #expect(Ayudante.request("¿Qué modelo estás utilizando?", lexicon: lexicon) == "¿Qué modelo estás utilizando?")
    }

    @Test func englishAsksToo() {
        #expect(Ayudante.question(in: "VozKey, how do I play music?") == "how do I play music?")
    }

    @Test(arguments: ["le dije a VozKey que pare", "hola vozkey", "el bosque está lejos", "voces que oigo", "vozkeys"])
    func onlyAtTheStartAndAsAWord(_ text: String) {
        #expect(Ayudante.question(in: text) == nil)
    }

    @Test(arguments: ["Bosky. ¿Cómo veo qué agentes están trabajando?", " Bosky, ¿Cómo veo qué agentes están trabajando?"])
    func boskyIsTheName(_ text: String) {
        #expect(Ayudante.question(in: text) == "¿Cómo veo qué agentes están trabajando?")
    }

    @Test func theNameIsWrittenRight() {
        #expect(Ayudante.named("Bosky, ¿qué hora es?") == "VozKey, ¿qué hora es?")
        #expect(Ayudante.named(" voz key. hola") == " VozKey. hola")
        #expect(Ayudante.named("hola bosky") == "hola bosky")
        #expect(Ayudante.nameSpan(in: "Boz key, hola") == 0..<7)
    }

    @Test func theHighlightShowsTheRightName() {
        let out = VoiceCommand.highlighted("Bosky, ¿qué hora es?", abbreviations: [])
        #expect(String(out.characters) == "VozKey, ¿qué hora es?")
        #expect(out.runs.first { String(out[$0.range].characters) == "VozKey" }?.inlinePresentationIntent == .stronglyEmphasized)
    }

    @Test func theNameAloneAsksNothing() {
        #expect(Ayudante.question(in: "VozKey.") == "")
    }

    @Test func aQuestionRunsNoCommandItNamesButEnviarEndsIt() {
        let spotify = CommandLexicon.for(.spanish, store: VoiceCommandStore(storage: InMemoryStorage()), plugins: registry())
        #expect(VoiceCommand.match("VozKey, cómo pulso intro", shortcuts: [cerrar], lexicon: spotify) == nil)
        #expect(VoiceCommand.match("VozKey, pon Malamente en spotify", shortcuts: [cerrar], lexicon: spotify) == nil)
        #expect(VoiceCommand.match("VozKey cómo cierro la cerrar app", shortcuts: [cerrar], lexicon: spotify) == nil)
        #expect(VoiceCommand.match("VozKey, cómo pulso intro publicar", shortcuts: [cerrar], lexicon: spotify)?.command == .send)
    }

    @Test(arguments: [("sí", true), ("Sí.", true), ("yes", true), ("no", false), ("No.", false), ("cancela", false)])
    func yesAndNo(_ said: String, _ expected: Bool) {
        #expect(Ayudante.confirmation(said) == expected)
    }

    @Test func otherWordsConfirmNothing() {
        #expect(Ayudante.confirmation("sí, pero luego") == nil)
    }

    // MARK: Catalog

    @Test func theCatalogHoldsWhatIsOn() throws {
        let c = try catalog()
        #expect(c.entry("enter")?.command == .key(.enter))
        #expect(c.entry("enter")?.phrase == "intro / enter")
        #expect(c.entry("a1")?.command == .shortcut(cerrar))
        #expect(c.entries.contains { $0.command == .switchTo("Mac") })
        #expect(c.entries.filter { if case .switchTo = $0.command { true } else { false } }.count == 1) // a hueco without a name is left out
        let search = try #require(c.entries.first { $0.takesText })
        #expect(search.phrase.hasSuffix("<texto> en spotify"))
        #expect(c.phrasesOnly.map(\.phrase).contains("publicar"))
        #expect(!c.entries.contains { $0.command == .send || $0.command == .stop || $0.command == .clear })
    }

    @Test func anInactivePluginIsLeftOut() throws {
        let r = registry()
        r.setActive("spotify", false)
        let c = AyudanteCatalog.build(lexicon: lexicon, shortcuts: [], plugins: r, padButtons: [], targets: [])
        #expect(!c.entries.contains { if case .plugin = $0.command { true } else { false } })
    }

    @Test func idsAreUnique() throws {
        let ids = try catalog().entries.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func aBigCatalogKeepsTheEntriesClosestToTheQuestion() {
        let many = (0..<100).map { Shortcut(phrase: "atajo \($0)", steps: []) } + [Shortcut(phrase: "abrir terminal", steps: [])]
        let c = AyudanteCatalog.build(lexicon: lexicon, shortcuts: many, plugins: registry(), padButtons: [], targets: [])
        let kept = c.relevant(to: "¿cómo abro la terminal?")
        #expect(kept.count == AyudanteCatalog.maxEntries)
        #expect(kept.contains { $0.phrase == "abrir terminal" })
        #expect(c.instructions(for: "terminal", english: false).count < 6000)
    }

    // MARK: Reply

    @Test func aValidReplyProposesItsCommand() throws {
        let p = Ayudante.proposal(from: #"{"answer": "Di «intro».", "command": "enter", "args": {}}"#, catalog: try catalog())
        #expect(p == AyudanteProposal(answer: "Di «intro».", command: .key(.enter), title: "Intro"))
    }

    @Test func theIdOfAnotherLineGivesWayToThePhraseItSays() throws {
        let c = try catalog()
        let mac = try #require(c.entries.first { $0.command == .switchTo("Mac") })
        let p = Ayudante.proposal(from: "{\"answer\": \"Di «intro».\", \"command\": \"\(mac.id)\", \"args\": {}}", catalog: c)
        #expect(p.command == .key(.enter))
    }

    @Test func anIdTheAnswerDoesNotSayProposesNothing() throws {
        let c = try catalog()
        let mac = try #require(c.entries.first { $0.command == .switchTo("Mac") })
        let p = Ayudante.proposal(from: "{\"answer\": \"Di «qué hacen los agentes».\", \"command\": \"\(mac.id)\"}", catalog: c)
        #expect(p.command == nil && p.title == nil)
    }

    @Test func aTextCommandTakesItsText() throws {
        let c = try catalog()
        let id = try #require(c.entries.first { $0.takesText }).id
        let reply = "```json\n{\"answer\": \"Di «pon Malamente en Spotify».\", \"command\": \"\(id)\", \"args\": {\"text\": \"pon Malamente\"}}\n```"
        let p = Ayudante.proposal(from: reply, catalog: c)
        guard case let .plugin(_, _, args) = p.command else { Issue.record("no command"); return }
        #expect(args["text"] == "pon Malamente")
    }

    @Test func aTextCommandWithoutTextProposesNothing() throws {
        let c = try catalog()
        let id = try #require(c.entries.first { $0.takesText }).id
        #expect(Ayudante.proposal(from: "{\"answer\": \"Vale\", \"command\": \"\(id)\"}", catalog: c).command == nil)
    }

    @Test func anUnknownIdOnlyAnswers() throws {
        let p = Ayudante.proposal(from: #"{"answer": "Hecho", "command": "rm -rf", "args": {}}"#, catalog: try catalog())
        #expect(p == AyudanteProposal(answer: "Hecho", command: nil, title: nil))
    }

    @Test func garbageIsTheAnswer() throws {
        let c = try catalog()
        #expect(Ayudante.proposal(from: "<think>hmm</think>Di intro.", catalog: c) == AyudanteProposal(answer: "Di intro.", command: nil, title: nil))
        #expect(Ayudante.proposal(from: "{nope", catalog: c).command == nil)
        #expect(Ayudante.proposal(from: #"{"command": 3}"#, catalog: c).command == nil)
    }

    @Test func theEchoedCatalogLineFromThePhoneSaysThePhrase() throws {
        let c = try catalog()
        let search = try #require(c.entries.first { $0.takesText })
        let p = Ayudante.proposal(from: "\(search.id) | ponme <texto> en spotify | texto", catalog: c)
        #expect(p.command == nil)
        #expect(!p.answer.contains("|") && !p.answer.contains(search.id) && !p.answer.contains("<"))
        #expect(p.answer.contains("en spotify"))
    }

    @Test func anEchoedIdOfAPlainCommandProposesIt() throws {
        let p = Ayudante.proposal(from: "[enter] «intro / enter»: Intro", catalog: try catalog())
        #expect(p.command == .key(.enter))
        #expect(p.answer == "Di «intro».")
        #expect(Ayudante.proposal(from: "a1", catalog: try catalog()).command == .shortcut(cerrar))
    }

    @Test func answersNeverShowIdsOrPlaceholders() throws {
        let c = try catalog()
        let id = try #require(c.entries.first { $0.takesText }).id
        let p = Ayudante.proposal(from: "{\"answer\": \"Usa [\(id)]: di pon <texto> en spotify\", \"command\": \"\(id)\"}", catalog: c)
        #expect(p.answer == "Usa di pon … en spotify")
    }

    @Test func aGenericQuestionForATextCommandAnswersWithItsPhrase() throws {
        let c = try catalog()
        let id = try #require(c.entries.first { $0.takesText }).id
        let p = Ayudante.proposal(from: "{\"command\": \"\(id)\", \"args\": {}}", catalog: c)
        #expect(p.command == nil)
        #expect(p.answer.hasPrefix("Di «") && p.answer.contains("… en spotify"))
    }

    // MARK: Flow

    @Test func askShowsTheCardAndConfirmRunsOnce() async throws {
        let model = FakeAyudanteModel(reply: #"{"answer": "Di intro", "command": "enter"}"#)
        let a = Ayudante(model: model)
        await a.ask("¿cómo pulso intro?", catalog: try catalog(), english: false)
        #expect(a.pending?.command == .key(.enter))
        #expect(model.asked.first?.instructions.contains("- [enter] «intro / enter»: Intro") == true)
        var ran: [VoiceCommand] = []
        try await a.confirm { ran.append($0) }
        try await a.confirm { ran.append($0) }
        #expect(ran == [.key(.enter)])
        #expect(a.pending == nil)
    }

    @Test func cancelRunsNothing() async throws {
        let a = Ayudante(model: FakeAyudanteModel(reply: #"{"answer": "Di intro", "command": "enter"}"#))
        await a.ask("¿cómo pulso intro?", catalog: try catalog(), english: false)
        a.cancel()
        var ran: [VoiceCommand] = []
        try await a.confirm { ran.append($0) }
        #expect(ran.isEmpty)
        #expect(a.pending == nil)
    }

    @Test func withoutTheModelItSaysSo() async throws {
        let model = FakeAyudanteModel(reply: "x", unavailable: "Descarga Qwen3 1.7B más abajo")
        let p = await Ayudante(model: model).ask("¿qué hago?", catalog: try catalog(), english: false)
        #expect(p.answer.contains("Descarga Qwen3 1.7B"))
        #expect(p.command == nil)
        #expect(model.asked.isEmpty)
    }

    @Test func aModelThatDoesNotAnswerSaysSo() async throws {
        let p = await Ayudante(model: FakeAyudanteModel(reply: nil)).ask("¿qué hago?", catalog: try catalog(), english: false)
        #expect(p.command == nil)
        #expect(!p.answer.isEmpty)
    }
}
