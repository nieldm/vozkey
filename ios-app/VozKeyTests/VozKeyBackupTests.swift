import Foundation
import Testing
@testable import VozKey

struct VozKeyBackupTests {
    struct Layout: Codable, Equatable {
        var name: String
        var slots: [Int]
    }

    static let count = StorageKey("count", default: 3)
    static let enabled = StorageKey("enabled", default: false)
    static let words = StorageKey("words", default: [String]())
    static let layout = StorageKey("layout", version: 2, default: Layout(name: "", slots: []))
    static let peripheral = StorageKey<UUID?>("VozKeyControlPeripheral", default: nil)

    func userDefaults() -> UserDefaultsStorage {
        let name = "VozKeyBackupTests-\(UUID())"
        return UserDefaultsStorage(UserDefaults(suiteName: name)!, suiteName: name)
    }

    func filled(_ storage: any SettingsStorage) -> any SettingsStorage {
        storage[Self.count] = 7
        storage[Self.enabled] = true
        storage[Self.words] = ["hola", "adiós"]
        storage[Self.layout] = Layout(name: "Principal", slots: [1, 2])
        storage[Self.peripheral] = UUID()
        PrefixedStorage(storage, prefix: "plugin.x.")[Self.count] = 9
        return storage
    }

    @Test func roundTripsEveryKindOfValue() throws {
        let file = try VozKeyBackup.export(filled(userDefaults()))
        let restored = InMemoryStorage()
        let count = try VozKeyBackup.restore(file, into: restored)
        #expect(count == 5)
        #expect(restored[Self.count] == 7)
        #expect(restored[Self.enabled] == true)
        #expect(restored[Self.words] == ["hola", "adiós"])
        #expect(restored[Self.layout] == Layout(name: "Principal", slots: [1, 2]))
        #expect(PrefixedStorage(restored, prefix: "plugin.x.")[Self.count] == 9)
    }

    @Test func leavesOutThisPhonesSettings() throws {
        let storage = filled(InMemoryStorage())
        storage.set(true, forKey: "simulatedBoard")
        storage.set(true, forKey: UserDefaultsStorage.migratedMarker)
        let file = try VozKeyBackup.export(storage)
        let text = String(decoding: file, as: UTF8.self)
        for name in VozKeyBackup.excluded { #expect(!text.contains(name)) }
        let restored = InMemoryStorage()
        try VozKeyBackup.restore(file, into: restored)
        #expect(restored[Self.peripheral] == nil)
    }

    @Test func userDefaultsListsOnlyItsOwnValues() {
        let storage = userDefaults()
        storage[Self.count] = 1
        #expect(Set(storage.allObjects().keys) == ["count"])
    }

    @Test func refusesOtherFiles() {
        let storage = InMemoryStorage()
        #expect(throws: VozKeyBackup.ReadError.notVozKey) { try VozKeyBackup.restore(Data("hola".utf8), into: storage) }
        #expect(throws: VozKeyBackup.ReadError.notVozKey) {
            try VozKeyBackup.restore(Data(#"{"format":"otro","version":1,"settings":{}}"#.utf8), into: storage)
        }
        #expect(throws: VozKeyBackup.ReadError.newerVersion) {
            try VozKeyBackup.restore(Data(#"{"format":"vozkey","version":2,"settings":{}}"#.utf8), into: storage)
        }
        #expect(storage.allObjects().isEmpty)
    }
}
