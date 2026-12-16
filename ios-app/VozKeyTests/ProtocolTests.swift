import Foundation
import Testing
@testable import VozKey

struct ProtocolTests {
    /// Reassembles writes the way the firmware does and returns the text.
    private func reassemble(_ chunks: [Data]) -> String {
        var bytes = Data()
        for (i, chunk) in chunks.enumerated() {
            #expect(chunk[0] == 0x01)
            #expect(Int(chunk[1] & 0x7F) == i)
            #expect((chunk[1] & 0x80 != 0) == (i == chunks.count - 1))
            bytes.append(chunk.dropFirst(2))
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    @Test func shortTextIsOneLastChunk() throws {
        let chunks = try VozKeyProtocol.textChunks("hola", maxWrite: 20)
        #expect(chunks == [Data([0x01, 0x80]) + Data("hola".utf8)])
    }

    @Test func everyChunkIsValidUTF8AndFitsTheWrite() throws {
        let text = "¿Qué tal, señor? ¡Ñu! pingüino 👋🏽 ya…"
        for maxWrite in [6, 7, 8, 9, 20, 182, 244] {
            let chunks = try VozKeyProtocol.textChunks(text, maxWrite: maxWrite)
            for chunk in chunks {
                #expect(chunk.count <= maxWrite)
                #expect(String(data: chunk.dropFirst(2), encoding: .utf8) != nil)
            }
            #expect(reassemble(chunks) == text)
        }
    }

    @Test func rejectsTextNeedingMoreThan128Chunks() {
        let text = String(repeating: "a", count: 4 * 129)
        #expect(throws: VozKeyProtocol.ChunkError.tooLong(chunks: 129)) {
            try VozKeyProtocol.textChunks(text, maxWrite: 6)
        }
    }

    @Test func rejectsEmptyText() {
        #expect(throws: VozKeyProtocol.ChunkError.empty) {
            try VozKeyProtocol.textChunks("", maxWrite: 20)
        }
    }

    @Test func keyCommand() {
        #expect(VozKeyProtocol.key(.enter) == Data([0x07, 0x01]))
    }
}

struct FocusTests {
    @Test func parsesSlotAndName() {
        let v = VozKeyProtocol.parseFocus(Data([1]) + Data("World of Warcraft".utf8))
        #expect(v?.slot == 1)
        #expect(v?.app == "World of Warcraft")
    }

    @Test func emptyNameMeansNoFocus() {
        #expect(VozKeyProtocol.parseFocus(Data([2]))?.app == "")
        #expect(VozKeyProtocol.parseFocus(Data()) == nil)
    }
}
