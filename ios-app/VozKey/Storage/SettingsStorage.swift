import Foundation

/// A setting's place in `SettingsStorage`: its name, its value when nothing is saved, and the
/// older keys its value comes from. A changed format gets a new version and migrates the old key.
struct StorageKey<Value: Codable> {
    let name: String
    let defaultValue: Value
    fileprivate var older: [(name: String, read: (Any) -> Value?)] = []

    /// `version` becomes part of the name: ("VozKeyPad", version: 2) is "VozKeyPad.v2".
    init(_ name: String, version: Int? = nil, default defaultValue: Value) {
        self.name = version.map { "\(name).v\($0)" } ?? name
        self.defaultValue = defaultValue
    }

    /// When this key holds nothing, the value saved under `name` as `Old`, converted. The first
    /// read copies it to this key and leaves the old key in place.
    func migrating<Old: Codable>(from name: String, as _: Old.Type, _ convert: @escaping (Old) -> Value?) -> Self {
        var key = self
        key.older.append((name, { StoredValue.decode(Old.self, from: $0).flatMap(convert) }))
        return key
    }
}

/// Where the app keeps its settings. Stores read and write typed values with `self[key]`;
/// an implementation only keeps property-list objects by name.
protocol SettingsStorage: AnyObject {
    func object(forKey name: String) -> Any?
    /// nil removes the value.
    func set(_ object: Any?, forKey name: String)
    /// Removes every value whose name starts with `prefix`, as «Olvidar cuenta» needs.
    func removeAll(prefixed prefix: String)
    /// Every saved value by name, for the backup file.
    func allObjects() -> [String: Any]
}

extension SettingsStorage {
    /// The saved value, else the first older key that decodes, else the default. Setting nil
    /// (for an optional value) removes it.
    subscript<Value>(key: StorageKey<Value>) -> Value {
        get {
            if let saved = object(forKey: key.name).flatMap({ StoredValue.decode(Value.self, from: $0) }) { return saved }
            for old in key.older {
                if let value = object(forKey: old.name).flatMap(old.read) {
                    self[key] = value
                    return value
                }
            }
            return key.defaultValue
        }
        set {
            guard let json = try? JSONEncoder().encode(newValue) else { return }
            set(StoredValue.object(json), forKey: key.name)
        }
    }
}

/// How a value is kept: strings, numbers, booleans and lists of strings as themselves, which is
/// how the app saved them before `SettingsStorage`; anything else as JSON data.
private enum StoredValue {
    static func object(_ json: Data) -> Any? {
        switch try? JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed) {
        case is NSNull: nil
        case let text as String: text
        case let number as NSNumber: number
        case let list as [String]: list
        default: json
        }
    }

    static func decode<T: Decodable>(_: T.Type, from object: Any) -> T? {
        let json: Data? = if let data = object as? Data {
            data
        } else if JSONSerialization.isValidJSONObject([object]) {
            try? JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed)
        } else {
            nil
        }
        return json.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}

/// Settings in `UserDefaults`. `app` is the one the app uses: the App Group shared with the
/// Live Activity extension, filled once from the app's own defaults where settings lived before.
final class UserDefaultsStorage: SettingsStorage {
    static let appGroup = "group.com.nieldm.vozkey"
    static let app: UserDefaultsStorage = {
        guard let group = UserDefaults(suiteName: appGroup) else { return UserDefaultsStorage(.standard) }
        let appDomain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
        copyOnce(appDomain, into: group)
        return UserDefaultsStorage(group, suiteName: appGroup)
    }()

    /// Set in the App Group once the app's old settings are copied into it.
    static let migratedMarker = "storage.appGroupMigrated"

    /// Copies `old` into `group` the first time, without overwriting what `group` already holds.
    /// The old values stay where they are for one version; the next one removes them.
    static func copyOnce(_ old: [String: Any], into group: UserDefaults) {
        guard !group.bool(forKey: migratedMarker) else { return }
        for (name, value) in old where group.object(forKey: name) == nil { group.set(value, forKey: name) }
        group.set(true, forKey: migratedMarker)
    }

    private let defaults: UserDefaults
    /// The suite's name, which `allObjects` reads; nil is the app's own defaults.
    private let domain: String?

    init(_ defaults: UserDefaults, suiteName: String? = nil) {
        self.defaults = defaults
        domain = suiteName ?? Bundle.main.bundleIdentifier
    }

    func object(forKey name: String) -> Any? { defaults.object(forKey: name) }

    func set(_ object: Any?, forKey name: String) {
        if let object { defaults.set(object, forKey: name) } else { defaults.removeObject(forKey: name) }
    }

    func removeAll(prefixed prefix: String) {
        for name in defaults.dictionaryRepresentation().keys where name.hasPrefix(prefix) { defaults.removeObject(forKey: name) }
    }

    /// Only this suite's own values: `dictionaryRepresentation` also holds the global domain.
    func allObjects() -> [String: Any] {
        domain.flatMap { defaults.persistentDomain(forName: $0) } ?? [:]
    }
}

/// Settings that live only as long as the object: tests and previews.
final class InMemoryStorage: SettingsStorage {
    private var objects: [String: Any] = [:]

    func object(forKey name: String) -> Any? { objects[name] }
    func set(_ object: Any?, forKey name: String) { objects[name] = object }
    func removeAll(prefixed prefix: String) { objects = objects.filter { !$0.key.hasPrefix(prefix) } }
    func allObjects() -> [String: Any] { objects }
}

/// The settings of one namespace (a plugin's), kept in `base` under names that start with `prefix`.
final class PrefixedStorage: SettingsStorage {
    let prefix: String
    private let base: any SettingsStorage

    init(_ base: any SettingsStorage, prefix: String) {
        self.base = base
        self.prefix = prefix
    }

    func object(forKey name: String) -> Any? { base.object(forKey: prefix + name) }
    func set(_ object: Any?, forKey name: String) { base.set(object, forKey: prefix + name) }
    func removeAll(prefixed prefix: String) { base.removeAll(prefixed: self.prefix + prefix) }
    func allObjects() -> [String: Any] {
        Dictionary(uniqueKeysWithValues: base.allObjects().compactMap { name, value in
            name.hasPrefix(prefix) ? (String(name.dropFirst(prefix.count)), value) : nil
        })
    }
}
