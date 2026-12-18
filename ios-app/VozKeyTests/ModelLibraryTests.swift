import Foundation
import Testing
@testable import VozKey

struct ModelLibraryTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "Model Library Tests-\(UUID())")

    /// What a finished download leaves: the model folder plus the `ready` file naming it.
    func fakeDownload(_ model: SpeechModel, finished: Bool) throws {
        let base = root.appending(path: model.rawValue)
        try FileManager.default.createDirectory(at: base.appending(path: "weights"), withIntermediateDirectories: true)
        if finished { try "weights".write(to: base.appending(path: "ready"), atomically: true, encoding: .utf8) }
    }

    @Test func appleIsAlwaysReadyAndLocalModelsStartMissing() {
        let library = ModelLibrary<SpeechModel>(root: root)
        #expect(library.state(of: .apple) == .ready)
        #expect(library.state(of: .parakeet) == .missing)
        #expect(library.folder(for: .whisper) == nil)
    }

    @Test func onlyAFinishedDownloadCountsAsReady() throws {
        try fakeDownload(.parakeet, finished: true)
        try fakeDownload(.whisper, finished: false)
        let library = ModelLibrary<SpeechModel>(root: root)
        #expect(library.state(of: .parakeet) == .ready)
        #expect(library.folder(for: .parakeet)?.lastPathComponent == "weights")
        #expect(library.sizes[.parakeet] != nil)
        #expect(library.sizes[.whisper] == nil)
        #expect(library.state(of: .whisper) == .missing)
    }

    @Test func deleteRemovesTheModel() async throws {
        try fakeDownload(.parakeet, finished: true)
        let library = ModelLibrary<SpeechModel>(root: root)
        await library.delete(.parakeet)
        #expect(library.state(of: .parakeet) == .missing)
        #expect(library.sizes[.parakeet] == nil)
        #expect(ModelLibrary<SpeechModel>(root: root).state(of: .parakeet) == .missing)
    }

    /// Parakeet returns a folder that does not exist (it loads from the parent), under a path with a space.
    @Test func aDownloadedModelStaysReadyAfterRelaunch() throws {
        let library = ModelLibrary<SpeechModel>(root: root)
        let base = root.appending(path: "parakeet")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try library.markReady(.parakeet, folder: base.appending(path: "parakeet-v3"))
        let reopened = ModelLibrary<SpeechModel>(root: root)
        #expect(reopened.state(of: .parakeet) == .ready)
        #expect(reopened.folder(for: .parakeet)?.lastPathComponent == "parakeet-v3")
    }
}
