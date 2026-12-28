import Foundation
import Testing
@testable import VozKey

struct HistoryTests {
    func freshFile() -> URL { .temporaryDirectory.appending(path: "HistoryTests-\(UUID())/History.jsonl") }

    func freshStore() -> (HistoryStore, URL) {
        let file = freshFile()
        return (HistoryStore(file: file), file)
    }

    @Test func failedSendKeepsTheTextAfterRelaunch() {
        let (store, file) = freshStore()
        let id = store.record("un mensaje larguísimo")
        store.mark(id, sent: false, error: "The request is not supported")
        let reopened = HistoryStore(file: file)
        #expect(reopened.items.first?.text == "un mensaje larguísimo")
        #expect(reopened.items.first?.state == .failed)
        #expect(reopened.items.count == 1)
    }

    @Test func newestFirstAndCapped() {
        let (store, _) = freshStore()
        for i in 0..<(HistoryStore.limit + 5) { store.record("m\(i)") }
        #expect(store.items.count == HistoryStore.limit)
        #expect(store.items.first?.text == "m\(HistoryStore.limit + 4)")
    }

    @Test func blankIsIgnored() {
        let (store, _) = freshStore()
        #expect(store.record("   ") == nil)
        #expect(store.items.isEmpty)
    }

    @Test func aCommandSurvivesRelaunch() {
        let (store, file) = freshStore()
        store.record(.switchTo("mac"), target: 2)
        let reopened = HistoryStore(file: file)
        #expect(reopened.items.first?.command == .switchTo("mac"))
        #expect(reopened.items.first?.target == 2)
        #expect(reopened.items.first?.state == .sent)
    }

    @Test func deleteAndClearSurviveRelaunch() throws {
        let (store, file) = freshStore()
        let first = try #require(store.record("uno"))
        store.record("dos")
        store.delete(first)
        #expect(HistoryStore(file: file).items.map(\.text) == ["dos"])
        store.clear()
        store.record("tres")
        #expect(HistoryStore(file: file).items.map(\.text) == ["tres"])
    }

    /// Many more changes than the limit: the file is rewritten along the way and still reads back the same.
    @Test func aLongUseReadsBackTheSame() {
        let (store, file) = freshStore()
        for i in 0..<(3 * HistoryStore.limit) {
            let id = store.record("m\(i)")
            if i.isMultiple(of: 3) { store.mark(id, sent: true) }
            if i.isMultiple(of: 7), let id { store.delete(id) }
        }
        #expect(HistoryStore(file: file).items == store.items)
    }

    /// A crash while appending leaves half a line; what came before it and after it still loads.
    @Test func aLineCutShortIsSkipped() throws {
        let (store, file) = freshStore()
        store.record("antes")
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"put":{"_0":{"te"#.utf8))
        try handle.close()
        store.record("después")
        #expect(HistoryStore(file: file).items.map(\.text) == ["después", "antes"])
    }

    @Test func historySavedBeforeCommandsStillLoads() throws {
        let defaults = UserDefaults(suiteName: "HistoryTests-\(UUID())")!
        let old = #"[{"id":"9C1F3C1E-6E0B-4E43-9C0B-1D2C3B4A5F60","date":0,"text":"hola","state":"sent"}]"#
        defaults.set(Data(old.utf8), forKey: "VozKeyHistory")
        let store = HistoryStore(file: freshFile(), migratingFrom: UserDefaultsStorage(defaults))
        #expect(store.items.map(\.text) == ["hola"])
        #expect(store.items.first?.command == nil)
    }

    /// The history kept in UserDefaults moves to the file once; the file wins from then on.
    @Test func theHistoryInUserDefaultsMovesToTheFileOnce() {
        let legacy = InMemoryStorage()
        legacy[HistoryStore.legacyKey] = [HistoryEntry(text: "viejo"), HistoryEntry(text: "más viejo")]
        let file = freshFile()
        HistoryStore(file: file, migratingFrom: legacy).record("nuevo")
        #expect(HistoryStore(file: file).items.map(\.text) == ["nuevo", "viejo", "más viejo"])
        legacy[HistoryStore.legacyKey] = [HistoryEntry(text: "otro")]
        #expect(HistoryStore(file: file, migratingFrom: legacy).items.map(\.text) == ["nuevo", "viejo", "más viejo"])
    }

    @Test func aCopiedDictationSurvivesRelaunch() throws {
        let (store, file) = freshStore()
        store.mark(store.record("sin placa"), .copied)
        #expect(HistoryStore(file: file).items.first?.state == .copied)
    }

    /// A file written before the copied state, with every state it knew, loads unchanged.
    @Test func aFileFromBeforeTheCopiedStateStillLoads() throws {
        let file = freshFile()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lines = ["sent", "failed", "pending"].enumerated().map { i, state in
            #"{"put":{"_0":{"id":"9C1F3C1E-6E0B-4E43-9C0B-1D2C3B4A5F6\#(i)","date":\#(i),"text":"t\#(i)","state":"\#(state)"}}}"#
        }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        let store = HistoryStore(file: file)
        #expect(store.items.map(\.state) == [.pending, .failed, .sent])
    }
}
