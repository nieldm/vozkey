import Foundation

/// The `.vozkey` file: the user's settings as JSON, without secrets (they stay in the Keychain)
/// and without what belongs to one phone. The History is not included.
/// `{"format":"vozkey","version":1,"settings":{name: value}}`; a value kept as JSON data is
/// written as `{"json": value}` so it reads back as data.
enum VozKeyBackup {
    static let format = "vozkey"
    static let version = 1
    /// Settings of this phone only: the paired board, the simulated board, the migration marker
    /// and the board's slot cache.
    static let excluded: Set<String> = [
        "VozKeyControlPeripheral", "simulatedBoard", UserDefaultsStorage.migratedMarker, "VozKeySlotCache",
    ]

    enum ReadError: Error, Equatable {
        case notVozKey, newerVersion
    }

    static func export(_ storage: any SettingsStorage) throws -> Data {
        var settings: [String: Any] = [:]
        for (name, value) in storage.allObjects() where !excluded.contains(name) {
            if let data = value as? Data {
                guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { continue }
                settings[name] = ["json": json]
            } else if value is String || value is NSNumber || value is [String] {
                settings[name] = value
            }
        }
        let file: [String: Any] = ["format": format, "version": version, "settings": settings]
        return try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys])
    }

    /// Writes the file's settings into `storage`, replacing those names, and returns how many.
    @discardableResult
    static func restore(_ file: Data, into storage: any SettingsStorage) throws -> Int {
        guard let root = try? JSONSerialization.jsonObject(with: file) as? [String: Any],
              root["format"] as? String == format,
              let fileVersion = root["version"] as? Int,
              let settings = root["settings"] as? [String: Any]
        else { throw ReadError.notVozKey }
        guard fileVersion <= version else { throw ReadError.newerVersion }
        var count = 0
        for (name, value) in settings where !excluded.contains(name) {
            let object: Any? = if let wrapped = value as? [String: Any], wrapped.count == 1, let json = wrapped["json"] {
                try? JSONSerialization.data(withJSONObject: json, options: .fragmentsAllowed)
            } else if value is String || value is NSNumber || value is [String] {
                value
            } else {
                nil
            }
            guard let object else { continue }
            storage.set(object, forKey: name)
            count += 1
        }
        return count
    }
}
