import Foundation
import Testing
@testable import VozKey

struct HistoryTests {
    func freshStore() -> (HistoryStore, UserDefaults) {
        let defaults = UserDefaults(suiteName: "HistoryTests-\(UUID())")!
        return (HistoryStore(defaults: defaults), defaults)
    }

    @Test func failedSendKeepsTheTextAfterRelaunch() {
        let (store, defaults) = freshStore()
        let id = store.record("un mensaje larguísimo")
        store.mark(id, sent: false, error: "The request is not supported")
        let reopened = HistoryStore(defaults: defaults)
        #expect(reopened.items.first?.text == "un mensaje larguísimo")
        #expect(reopened.items.first?.state == .failed)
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

    @Test func historySavedBeforeCommandsStillLoads() throws {
        let defaults = UserDefaults(suiteName: "HistoryTests-\(UUID())")!
        let old = #"[{"id":"9C1F3C1E-6E0B-4E43-9C0B-1D2C3B4A5F60","date":0,"text":"hola","state":"sent"}]"#
        defaults.set(Data(old.utf8), forKey: "VozKeyHistory")
        let store = HistoryStore(defaults: defaults)
        #expect(store.items.map(\.text) == ["hola"])
        #expect(store.items.first?.command == nil)
    }

    @Test func aCommandSurvivesRelaunch() {
        let (store, defaults) = freshStore()
        store.record(.switchTo("mac"), target: 2)
        let reopened = HistoryStore(defaults: defaults)
        #expect(reopened.items.first?.command == .switchTo("mac"))
        #expect(reopened.items.first?.target == 2)
        #expect(reopened.items.first?.state == .sent)
    }
}
