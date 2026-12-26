import Foundation
import Testing
@testable import VozKey

struct ShortcutTests {
    let quit = Shortcut(phrase: "cerrar app", steps: [.keys([KeyCombo(modifiers: KeyCombo.gui, key: 0x14)])],
                        variants: [1: [.keys([KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)])]])
    let send = Shortcut(phrase: "publicar", combo: KeyCombo(modifiers: KeyCombo.ctrl, key: 0x28))

    @Test func phraseAtEnd() {
        let r = VoiceCommand.parse("Hasta luego, Cerrar App.", shortcuts: [quit])
        #expect(r?.command == .shortcut(quit))
        #expect(r?.before == "Hasta luego")
    }

    @Test func notAtEndIsText() {
        #expect(VoiceCommand.parse("voy a cerrar app ahora", shortcuts: [quit]) == nil)
        #expect(VoiceCommand.parse("descerrar app", shortcuts: [quit])?.command != .shortcut(quit))
    }

    @Test func shortcutShadowsBuiltIn() {
        #expect(VoiceCommand.parse("hola publicar", shortcuts: [send])?.command == .shortcut(send))
        #expect(VoiceCommand.parse("hola publicar", shortcuts: [])?.command == .send)
    }

    @Test func variantPerTarget() {
        #expect(quit.steps(for: 0) == quit.steps)
        #expect(quit.steps(for: 1) == [.keys([KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)])])
    }

    @Test func spanCoversPhrase() {
        let text = "adiós cerrar app"
        let span = VoiceCommand.match(text, shortcuts: [quit])?.span
        #expect(span == 6..<16)
    }

    @Test func wire() {
        #expect(VozKeyProtocol.keyCombo(target: 0xFF, [KeyCombo(modifiers: KeyCombo.gui, key: 0x14)]) == Data([0x0D, 0xFF, 0x08, 0x14]))
        #expect(Shortcut.display(quit.steps) == "⌘Q")
        let clearAll = [KeyCombo(modifiers: KeyCombo.gui, key: 0x04), KeyCombo(modifiers: 0, key: 0x4C)]
        #expect(VozKeyProtocol.keyCombo(target: 2, clearAll) == Data([0x0D, 2, 0x08, 0x04, 0x00, 0x4C]))
        #expect(Shortcut.display([.keys(clearAll)]) == "⌘A → Del ⌦")
    }

    @Test func defaultsDecode() throws {
        let data = try JSONEncoder().encode(Shortcut.defaults)
        #expect(try JSONDecoder().decode([Shortcut].self, from: data) == Shortcut.defaults)
    }
}

struct ShortcutStoreTests {
    @Test func savesToItsOwnStorage() {
        let storage = InMemoryStorage()
        let standardBefore = UserDefaults.standard.data(forKey: "VozKeyShortcuts.v3")
        let mine = [Shortcut(phrase: "solo aquí", combo: KeyCombo(modifiers: 0, key: 0x28))]

        ShortcutStore(storage: storage).items = mine

        #expect(UserDefaults.standard.data(forKey: "VozKeyShortcuts.v3") == standardBefore)
        #expect(ShortcutStore(storage: storage).items == mine)
    }
}

struct OpeningPunctuationTests {
    @Test func questionAroundCommandLeavesNoStray() {
        let quit = Shortcut(phrase: "cerrar app", combo: KeyCombo(modifiers: KeyCombo.gui, key: 0x14))
        #expect(VoiceCommand.parse("Hola. ¿Cerrar app?", shortcuts: [quit])?.before == "Hola.")
        #expect(VoiceCommand.parse("Listo, ¡publicar!", shortcuts: [])?.before == "Listo")
    }
}

struct StopCommandTests {
    @Test func stopWords() {
        #expect(VoiceCommand.parse("eso es todo, parar", shortcuts: [])?.command == .stop)
        #expect(VoiceCommand.parse("vale, deja de escuchar.", shortcuts: [])?.before == "vale")
        #expect(VoiceCommand.parse("Dejar de escuchar", shortcuts: [])?.command == .stop)
        #expect(VoiceCommand.parse("no voy a parar de reír", shortcuts: []) == nil)
    }
}

struct ShortcutMigrationTests {
    let cmdA = KeyCombo(modifiers: KeyCombo.gui, key: 0x04)
    let del = KeyCombo(modifiers: 0, key: 0x4C)
    let enter = KeyCombo(modifiers: 0, key: 0x28)
    let altF4 = KeyCombo(modifiers: KeyCombo.alt, key: 0x3D)

    /// v2 as it was saved: steps of key combos, where key 0 with no text is the dictated text and
    /// key 0 with text is fixed text; variants keyed by slot, encoded as a flat list.
    @Test func v2ShortcutsLoadAsTheSamePasos() throws {
        let v2 = #"""
        [{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","phrase":"susurrar",
          "steps":[{"modifiers":8,"key":4},{"modifiers":0,"key":76},{"modifiers":0,"key":0},
                   {"modifiers":0,"key":0,"text":"/w Ana "},{"modifiers":0,"key":40}],
          "variants":[1,[{"modifiers":4,"key":61}]],"app":"World of Warcraft"},
         {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","phrase":"recarga","steps":[],"variants":[],"mando":"x"}]
        """#
        let storage = InMemoryStorage()
        storage.set(Data(v2.utf8), forKey: "VozKeyShortcuts.v2")

        let items = ShortcutStore(storage: storage).items

        // «expulsar teclado» is added once to stores made before it.
        #expect(items.count == 3)
        #expect(items.last == Shortcut.keyboard)
        let whisper = try #require(items.first)
        #expect(whisper.id == UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        #expect(whisper.phrase == "susurrar")
        #expect(whisper.steps == [.keys([cmdA, del]), .dictated, .text("/w Ana "), .keys([enter])])
        #expect(whisper.variants == [1: [.keys([altF4])]])
        #expect(whisper.app == "World of Warcraft")
        #expect(whisper.summary == "⌘A → Del ⌦ → texto → «/w Ana » → Enter")
        #expect(items[1].mando == .x && items[1].steps.isEmpty)
        // The first read copies them to v3, so the next launch reads v3.
        #expect(storage.object(forKey: "VozKeyShortcuts.v3") != nil)
    }

    @Test func pasosSurviveSaveAndLoad() {
        let storage = InMemoryStorage()
        var all = Shortcut(phrase: "todo", steps: [.keys([enter]), .text("gg"), .dictated, .pad(.host(HostAction(kind: .playPause))),
                                                   .command(.switchTo("mac")), .wait(seconds: 2)])
        all.variants = [2: [.pad(.shortcut(UUID()))]]
        ShortcutStore(storage: storage).items = [all]
        #expect(ShortcutStore(storage: storage).items == [all])
    }

    @Test func oldSavedStepsStillDecode() throws {
        let old = Data(#"{"modifiers":8,"key":20}"#.utf8)
        #expect(try JSONDecoder().decode(KeyCombo.self, from: old) == KeyCombo(modifiers: 8, key: 20))
    }
}

struct ShortcutRunnerTests {
    typealias P = VozKeyProtocol
    let board = FakeBoard()
    let history = HistoryStore(file: .temporaryDirectory.appending(path: "ShortcutRunnerTests-\(UUID()).jsonl"))
    let cmdQ = KeyCombo(modifiers: KeyCombo.gui, key: 0x14)
    let enter = KeyCombo(modifiers: 0, key: 0x28)
    let playPause = HostAction(kind: .playPause)

    func runner() throws -> CommandRunner {
        let targets = [try CommandRunnerTests.target(0, name: "Mac"), try CommandRunnerTests.target(1, name: "Deck")]
        return CommandRunner(link: board, board: { (0, targets) }, stopDictation: { "" }, history: history, polish: { $0 })
    }

    @Test func pasosRunInOrderAndCambiarAKeepsTheRestOnTheOtherComputer() async throws {
        let atajo = Shortcut(phrase: "a la deck", steps: [.keys([cmdQ]), .command(.switchTo("deck")), .pad(.keys([enter])),
                                                          .pad(.host(playPause)), .text("gg"), .wait(seconds: 0)])
        try await runner().perform([.shortcut(atajo)], text: "hola")
        #expect(board.sent == [.text("hola"), .command(P.keyCombo(target: P.broadcastTarget, [cmdQ])), .command(P.setTarget(1)),
                               .command(P.keyCombo(target: P.broadcastTarget, [enter])),
                               .command(P.hostAction(target: P.broadcastTarget, playPause)), .text("gg")])
        #expect(history.items.first?.state == .sent)
    }

    @Test func aFailingPasoStopsTheRestAndGoesToTheHistorial() async throws {
        let atajo = Shortcut(phrase: "a la tele", steps: [.keys([cmdQ]), .command(.switchTo("tele")), .keys([enter])])
        let failure = try #require(await #expect(throws: PasoFailure.self) { try await runner().perform([.shortcut(atajo)], text: "") })
        #expect(failure.index == 1 && failure.paso == .command(.switchTo("tele")) && failure.reason == String(localized: "Sin destino"))
        #expect(board.sent == [.command(P.keyCombo(target: P.broadcastTarget, [cmdQ]))])
        let entry = try #require(history.items.first)
        #expect(entry.command == .shortcut(atajo) && entry.state == .failed)
        #expect(entry.error == failure.localizedDescription)
    }

    @Test func aPadButtonLaunchesAnAtajo() async throws {
        let store = ShortcutStore(storage: InMemoryStorage())
        let atajo = Shortcut(phrase: "salir", steps: [.keys([cmdQ])])
        store.items = [atajo]
        let r = try runner()
        #expect(try await PadRunner.perform(.shortcut(atajo.id), link: board, runner: r, shortcuts: store) == nil)
        #expect(board.sent == [.command(P.keyCombo(target: P.broadcastTarget, [cmdQ]))])
        #expect(history.items.first?.command == .shortcut(atajo))
        #expect(try await PadRunner.perform(.shortcut(UUID()), link: board, runner: r, shortcuts: store)
            == String(localized: "El atajo ya no existe"))
    }

    @Test func anAtajoThatLaunchesItselfStops() async throws {
        let store = ShortcutStore(storage: InMemoryStorage())
        var loop = Shortcut(phrase: "otra vez", steps: [.keys([enter])])
        loop.steps.append(.pad(.shortcut(loop.id)))
        store.items = [loop]
        await #expect(throws: PasoFailure.self) {
            try await PadRunner.perform(.shortcut(loop.id), link: board, runner: try runner(), shortcuts: store)
        }
        #expect(board.sent == [.command(P.keyCombo(target: P.broadcastTarget, [enter]))])
    }
}

/// MEDIA: the board's own media keys; «expulsar teclado» presses Expulsar.
struct MediaKeyTests {
    @Test func mediaIsTheTargetAndTheUsageLittleEndian() {
        #expect(VozKeyProtocol.media(target: 0xFE, .eject) == Data([0x10, 0xFE, 0xB8, 0x00]))
        #expect(VozKeyProtocol.media(target: 0xFF, .volumeUp) == Data([0x10, 0xFF, 0xE9, 0x00]))
    }

    @Test func theKeyboardShortcutIsAddedOnceAndStaysDeleted() {
        let storage = InMemoryStorage()
        let store = ShortcutStore(storage: storage)
        #expect(store.items.filter { $0.phrase == "expulsar teclado" }.count == 1)
        store.items.removeAll { $0.phrase == "expulsar teclado" }
        #expect(!ShortcutStore(storage: storage).items.contains { $0.phrase == "expulsar teclado" })
    }
}

struct NamedCommandTests {
    private let lexicon = CommandLexicon.for(.spanish, store: VoiceCommandStore(storage: InMemoryStorage()))
    private let shortcuts = [Shortcut.keyboard]

    @Test(arguments: ["VozKey, expulsar teclado.", "Voski expulsar teclado.", "Boski, expulsar teclado", "Expulsar teclado."])
    func theNameAndAShortcutRunIt(_ heard: String) {
        let ran = VoiceCommand.isolated(heard, shortcuts: shortcuts, lexicon: lexicon)
        #expect(ran?.commands == [.shortcut(.keyboard)])
        #expect(ran?.before == "")
    }

    @Test(arguments: ["VozKey, ¿cómo abro el teclado?", "VozKey, ¿cómo pulso intro?", "VozKey"])
    func aQuestionStaysAQuestion(_ heard: String) {
        #expect(VoiceCommand.isolated(heard, shortcuts: shortcuts, lexicon: lexicon) == nil)
        #expect(Ayudante.isTriggered(heard, lexicon: lexicon))
    }
}

struct KeyboardShortcutRenameTests {
    @Test func theFirstNameIsRenamedOnce() {
        let storage = InMemoryStorage()
        storage[ShortcutStore.key] = [Shortcut(phrase: "teclado", steps: Shortcut.keyboard.steps)]
        #expect(ShortcutStore(storage: storage).items.map(\.phrase) == ["expulsar teclado"])
        #expect(ShortcutStore(storage: storage).items.count == 1)
    }
}

struct ActivityBarsTests {
    @Test func theBarsFollowTheVoice() {
        #expect(DictationActivity.bars([]) == [0, 0, 0, 0, 0])
        #expect(DictationActivity.bars(Array(repeating: 0, count: 30) + Array(repeating: 1, count: 2)) == [0, 0, 0, 0, 4])
    }
}
