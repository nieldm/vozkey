import Foundation
import Testing
@testable import VozKey

struct StorageUsageTests {
    @Test func aFolderIsMeasuredAndEmptiedButKept() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appending(path: "a/b"), withIntermediateDirectories: true)
        try Data(count: 100_000).write(to: folder.appending(path: "a/b/x.bin"))
        #expect(StorageUsage.size(of: folder) >= 100_000)
        StorageUsage.empty(folder)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(StorageUsage.size(of: folder) == 0)
        #expect(StorageUsage.size(of: folder.appending(path: "nada")) == 0)
        try? FileManager.default.removeItem(at: folder)
    }
}
