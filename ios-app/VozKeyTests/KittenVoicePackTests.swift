import Foundation
import Testing
@testable import VozKey

/// The voice pack of Kitten, read from `voices_es.npz` in the Mac's cache (scripts/build-onnxruntime.sh downloads it).
struct KittenVoicePackTests {
    nonisolated static let folder = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"]
        .map { URL(filePath: $0).appending(path: "Library/Caches/vozkey/kitten-model") }
        .flatMap { FileManager.default.fileExists(atPath: $0.appending(path: "voices_es.npz").path) ? $0 : nil }

    @Test(.enabled(if: folder != nil, "Sin el modelo de Kitten en ~/Library/Caches/vozkey/kitten-model"))
    func theVoicePackHasFourVoicesOf510RowsOf256() throws {
        let pack = try KittenVoicePack(contentsOf: try #require(Self.folder).appending(path: "voices_es.npz"))
        #expect(pack.keys == Set(KittenVoice.allCases.map(\.rawValue)))
        // Values numpy reads from the same file.
        #expect(try pack.style(.sofia, row: 32).prefix(3) == [0.10150756686925888, 0.2560791075229645, 0.08637189865112305])
        #expect(try pack.style(.mateo, row: 32).prefix(3) == [-0.01013336144387722, 0.21035155653953552, -0.1961669921875])
        #expect(try pack.style(.sofia, row: 509).suffix(2) == [-0.7291015386581421, 0.9076172113418579])
        #expect(try pack.style(.sofia, row: 900) == pack.style(.sofia, row: 509))
        for voice in KittenVoice.allCases { #expect(try pack.style(voice, row: 0).count == 256) }
    }

    @Test func aPackThatIsNotAnUncompressedNumpyZipIsAnError() {
        #expect(throws: KittenError.self) { try KittenVoicePack(npz: Data("no es un zip".utf8)) }
        // A local zip header for «a.npy», deflated (method 8).
        var deflated = Data([0x50, 0x4B, 0x03, 0x04, 20, 0, 0, 0, 8, 0] + [UInt8](repeating: 0, count: 8))
        deflated += Data([4, 0, 0, 0, 4, 0, 0, 0, 5, 0, 0, 0]) + Data("a.npy".utf8) + Data([1, 2, 3, 4])
        let error = #expect(throws: KittenError.self) { try KittenVoicePack(npz: deflated) }
        #expect(error?.message.contains("comprimido") == true)
    }
}
