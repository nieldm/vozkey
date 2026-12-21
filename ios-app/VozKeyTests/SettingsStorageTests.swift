import Foundation
import Testing
@testable import VozKey

struct SettingsStorageTests {
    enum Backend: CaseIterable {
        case memory, userDefaults

        func make() -> any SettingsStorage {
            switch self {
            case .memory: InMemoryStorage()
            case .userDefaults: UserDefaultsStorage(UserDefaults(suiteName: "SettingsStorageTests-\(UUID())")!)
            }
        }
    }

    struct Layout: Codable, Equatable {
        var name: String
        var slots: [Int]
    }

    static let count = StorageKey("count", default: 3)
    static let layout = StorageKey("layout", version: 2, default: Layout(name: "Principal", slots: []))
    static let prompt = StorageKey<String?>("prompt", default: nil)

    @Test(arguments: Backend.allCases) func nothingSavedGivesTheDefault(_ backend: Backend) {
        let storage = backend.make()
        #expect(storage[Self.count] == 3)
        #expect(storage[Self.prompt] == nil)
    }

    @Test(arguments: Backend.allCases) func aSavedValueReadsBack(_ backend: Backend) {
        let storage = backend.make()
        storage[Self.count] = 7
        storage[Self.layout] = Layout(name: "Juego", slots: [1, 2])
        storage[Self.prompt] = "Sé breve."
        #expect(storage[Self.count] == 7)
        #expect(storage[Self.layout] == Layout(name: "Juego", slots: [1, 2]))
        #expect(storage[Self.prompt] == "Sé breve.")
    }

    @Test(arguments: Backend.allCases) func settingNilGoesBackToTheDefault(_ backend: Backend) {
        let storage = backend.make()
        storage[Self.prompt] = "Sé breve."
        storage[Self.prompt] = nil
        #expect(storage[Self.prompt] == nil)
        #expect(storage.object(forKey: "prompt") == nil)
    }

    @Test(arguments: Backend.allCases) func aValueThatNoLongerDecodesGivesTheDefault(_ backend: Backend) {
        let storage = backend.make()
        storage.set("no es un número", forKey: "count")
        #expect(storage[Self.count] == 3)
    }

    @Test func versionIsPartOfTheName() {
        #expect(Self.layout.name == "layout.v2")
        #expect(Self.count.name == "count")
    }

    @Test(arguments: Backend.allCases) func anOlderKeyMigratesOnce(_ backend: Backend) {
        let storage = backend.make()
        let old = StorageKey("layout", version: 1, default: [Int]())
        storage[old] = [4, 5]
        let key = Self.layout.migrating(from: "layout.v1", as: [Int].self) { Layout(name: "Antiguo", slots: $0) }
        #expect(storage[key] == Layout(name: "Antiguo", slots: [4, 5]))
        storage[old] = [9]
        #expect(storage[key] == Layout(name: "Antiguo", slots: [4, 5]))
        #expect(storage[old] == [9])
    }

    @Test(arguments: Backend.allCases) func theCurrentKeyWinsOverAnOlderOne(_ backend: Backend) {
        let storage = backend.make()
        storage[StorageKey("layout.v1", default: [Int]())] = [4, 5]
        storage[Self.layout] = Layout(name: "Nuevo", slots: [])
        let key = Self.layout.migrating(from: "layout.v1", as: [Int].self) { Layout(name: "Antiguo", slots: $0) }
        #expect(storage[key].name == "Nuevo")
    }

    @Test func persistsAcrossInstancesOverTheSameDefaults() {
        let defaults = UserDefaults(suiteName: "SettingsStorageTests-\(UUID())")!
        UserDefaultsStorage(defaults)[Self.layout] = Layout(name: "Juego", slots: [1])
        #expect(UserDefaultsStorage(defaults)[Self.layout] == Layout(name: "Juego", slots: [1]))
    }

    /// Before SettingsStorage the stores wrote plain property-list values with `defaults.set`.
    @Test func readsValuesSavedAsPlainPropertyLists() {
        let defaults = UserDefaults(suiteName: "SettingsStorageTests-\(UUID())")!
        defaults.set(false, forKey: "flag")
        defaults.set(0.8, forKey: "level")
        defaults.set("parakeet", forKey: "model")
        defaults.set(["Ragnaros", "SwiftUI"], forKey: "words")
        let board = UUID()
        defaults.set(board.uuidString, forKey: "board")
        let storage = UserDefaultsStorage(defaults)
        #expect(storage[StorageKey("flag", default: true)] == false)
        #expect(storage[StorageKey<Double>("level", default: 0.5)] == 0.8)
        #expect(storage[StorageKey("model", default: SpeechModel.apple)] == .parakeet)
        #expect(storage[StorageKey("words", default: [String]())] == ["Ragnaros", "SwiftUI"])
        #expect(storage[StorageKey<UUID?>("board", default: nil)] == board)
    }

    /// The same formats the other way, so a build from before SettingsStorage still reads them.
    @Test func writesPlainValuesAsPropertyListsAndTheRestAsJSON() throws {
        let defaults = UserDefaults(suiteName: "SettingsStorageTests-\(UUID())")!
        let storage = UserDefaultsStorage(defaults)
        storage[StorageKey("flag", default: true)] = false
        storage[StorageKey<Double>("level", default: 0.5)] = 0.8
        storage[StorageKey("model", default: SpeechModel.apple)] = .parakeet
        storage[StorageKey("words", default: [String]())] = ["Ragnaros"]
        storage[Self.layout] = Layout(name: "Juego", slots: [1])
        let board = UUID()
        storage[StorageKey<UUID?>("board", default: nil)] = board
        #expect(defaults.string(forKey: "board") == board.uuidString)
        #expect(defaults.object(forKey: "flag") as? Bool == false)
        #expect(defaults.double(forKey: "level") == 0.8)
        #expect(defaults.string(forKey: "model") == "parakeet")
        #expect(defaults.stringArray(forKey: "words") == ["Ragnaros"])
        let data = try #require(defaults.data(forKey: "layout.v2"))
        #expect(try JSONDecoder().decode(Layout.self, from: data) == Layout(name: "Juego", slots: [1]))
    }

    @Test func theAppGroupGetsTheOldSettingsOnce() {
        let group = UserDefaults(suiteName: "SettingsStorageTests-\(UUID())")!
        group.set("nuevo", forKey: "kept")

        UserDefaultsStorage.copyOnce(["words": ["Ragnaros"], "kept": "viejo"], into: group)
        #expect(group.stringArray(forKey: "words") == ["Ragnaros"])
        #expect(group.string(forKey: "kept") == "nuevo")

        group.removeObject(forKey: "words")
        UserDefaultsStorage.copyOnce(["words": ["Ragnaros"]], into: group)
        #expect(group.object(forKey: "words") == nil)
    }
}
