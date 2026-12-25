import Foundation

/// What VozKey takes on the phone, by part, and what «Liberar espacio» removes: what comes back by
/// itself (the caches, and the models not chosen), never the history or the models in use.
nonisolated enum StorageUsage {
    /// Bytes a folder or file takes on disk; 0 when it is not there.
    static func size(of url: URL) -> Int64 {
        let files = FileManager.default
        var isFolder: ObjCBool = false
        guard files.fileExists(atPath: url.path, isDirectory: &isFolder) else { return 0 }
        guard isFolder.boolValue else { return allocated(url) }
        let walk = files.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        return (walk?.allObjects as? [URL] ?? []).reduce(0) { $0 + allocated($1) }
    }

    private static func allocated(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0)
    }

    static var caches: URL { .cachesDirectory }
    static var temporary: URL { FileManager.default.temporaryDirectory }
    static var app: URL { Bundle.main.bundleURL }

    /// Empties a folder and keeps it.
    static func empty(_ folder: URL) {
        let files = FileManager.default
        for item in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            try? files.removeItem(at: item)
        }
    }

    static func text(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}
