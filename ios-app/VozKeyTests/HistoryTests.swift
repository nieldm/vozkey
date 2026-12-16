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
}
