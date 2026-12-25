import Foundation

/// Compilations of a model for the Neural Engine that never finished: when iOS ends the app while
/// it compiles Parakeet, the half-made copy (some 400 MB) stays in the caches, and each try adds one
/// until the iPhone is full. Removed at launch, before any model loads; finished copies stay.
nonisolated enum StaleModelCache {
    static func clean(caches: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
                      bundle: String = Bundle.main.bundleIdentifier ?? "com.nieldm.vozkey") {
        guard let root = caches?.appending(path: bundle).appending(path: "com.apple.e5rt.e5bundlecache") else { return }
        let files = FileManager.default
        guard let walk = files.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        var stale: [URL] = []
        for case let url as URL in walk where url.lastPathComponent.contains(".tmp.") {
            stale.append(url)
            walk.skipDescendants()
        }
        for url in stale { try? files.removeItem(at: url) }
    }
}
