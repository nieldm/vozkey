import Foundation
import Testing
@testable import VozKey

/// #60: «borrar» is «VozKey descartar», Deshacer brings the text back, and the Historial keeps it.
@MainActor
struct ClearUndoTests {
    private let lexicon = CommandLexicon.for(.spanish, store: VoiceCommandStore(storage: InMemoryStorage()))
    private let english = CommandLexicon.for(.english, store: VoiceCommandStore(storage: InMemoryStorage()))

    private func parse(_ text: String, _ lexicon: CommandLexicon? = nil) -> (commands: [VoiceCommand], before: String, span: Range<Int>)? {
        VoiceCommand.parseChain(text, shortcuts: [], lexicon: lexicon ?? self.lexicon)
    }

    @Test func plainBorrarIsDictation() {
        #expect(parse("y luego lo vamos a borrar") == nil)
        #expect(parse("borrar") == nil)
    }

    @Test func vozkeyBorrarAtTheEndClears() {
        let r = parse("un párrafo largo que no quiero, VozKey descartar.")
        #expect(r?.commands == [.clear] && r?.before == "un párrafo largo que no quiero")
        #expect(parse("otra cosa boski descartar")?.commands == [.clear])
        #expect(parse("oops VozKey clear", english)?.commands == [.clear])
    }

    @Test func vozkeyBorrarAloneClearsAndIsNoQuestion() {
        let r = parse("VozKey, descartar.")
        #expect(r?.commands == [.clear] && r?.before == "")
        #expect(parse("Boski descartar")?.commands == [.clear])
        // A real question still goes to the Ayudante and names commands without running them.
        #expect(parse("VozKey, ¿cómo pulso intro?") == nil)
    }

    @Test func deshacerOnlyAlone() {
        #expect(parse("deshacer")?.commands == [.undo])
        #expect(parse("VozKey, deshacer.")?.commands == [.undo])
        #expect(parse("undo", english)?.commands == [.undo])
        #expect(parse("hay que deshacer") == nil)
    }

    @Test func undoWithinTheWindow() {
        let undo = ClearUndo()
        undo.cleared("hola mundo ")
        #expect(undo.canUndo)
        #expect(undo.take() == "hola mundo")
        #expect(undo.take() == nil)
    }

    @Test func undoNotAfterTheWindow() async throws {
        let undo = ClearUndo(window: .milliseconds(50))
        undo.cleared("hola")
        try await Task.sleep(for: .milliseconds(300))
        #expect(!undo.canUndo && undo.take() == nil)
    }

    @Test func migrationReplacesOnlyUntouchedClearPhrases() {
        let storage = InMemoryStorage()
        storage[StorageKey("voiceCommands", default: [BuiltinCommand: [String]]())] = [.clear: VoiceCommandStore.oldClear, .send: ["mándalo"]]
        storage[StorageKey("voiceCommands.en", default: [BuiltinCommand: [String]]())] = [.clear: ["olvídalo"]]
        let store = VoiceCommandStore(storage: storage)
        #expect(store.phrases[.clear] == BuiltinCommand.clear.defaultPhrases)
        #expect(store.phrases[.send] == ["mándalo"])
        #expect(store.englishPhrases[.clear] == ["olvídalo"])
    }

    @Test func historyKeepsTheClearedText() {
        let file = URL.temporaryDirectory.appending(path: "ClearUndo-\(UUID())/History.jsonl")
        HistoryStore(file: file).record(.clear, cleared: " lo que dije ")
        #expect(HistoryStore(file: file).items.first?.cleared == "lo que dije")
    }

    @Test func oldEntriesDecode() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":0,"text":"borrar","state":"sent","command":{"clear":{}}}"#
        let entry = try JSONDecoder().decode(HistoryEntry.self, from: Data(old.utf8))
        #expect(entry.command == .clear && entry.cleared == nil)
    }
}
