import Foundation
import Testing
@testable import VozKey

struct StaleModelCacheTests {
    @Test func halfMadeCompilationsGoAndFinishedOnesStay() throws {
        let caches = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let root = caches.appending(path: "app/com.apple.e5rt.e5bundlecache/24B156/AAA")
        let stale = root.appending(path: "X.tmp.123_456.bundle/H17.bundle")
        let done = root.appending(path: "X.bundle/H17.bundle")
        for dir in [stale, done] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        StaleModelCache.clean(caches: caches, bundle: "app")
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "X.tmp.123_456.bundle").path))
        #expect(FileManager.default.fileExists(atPath: done.path))
        try? FileManager.default.removeItem(at: caches)
    }
}
