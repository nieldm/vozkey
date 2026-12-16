import Testing
@testable import VozKey

struct TextMessagesTests {
    @Test func shortTextIsOneMessage() {
        #expect(VozKeyProtocol.textMessages("hola") == ["hola"])
    }

    @Test func longTextSplitsAtSpacesWithinTheBoardBuffer() {
        let text = Array(repeating: "¿Qué tal, señor?", count: 300).joined(separator: " ")
        let parts = VozKeyProtocol.textMessages(text)
        #expect(parts.count > 1)
        #expect(parts.joined() == text)
        for p in parts {
            #expect(p.utf8.count <= VozKeyProtocol.maxMessageBytes)
        }
        for p in parts.dropLast() { #expect(p.last == " ") }
    }

    @Test func noSpacesNeverSplitsACharacter() {
        let text = String(repeating: "ñ", count: 1500)
        let parts = VozKeyProtocol.textMessages(text)
        #expect(parts.joined() == text)
        #expect(parts.allSatisfy { $0.utf8.count <= VozKeyProtocol.maxMessageBytes })
    }

    @Test func everyPartChunksAtTheRealMTU() throws {
        let text = String(repeating: "palabra ", count: 400)
        for part in VozKeyProtocol.textMessages(text) {
            let chunks = try VozKeyProtocol.textChunks(part, maxWrite: 244)
            #expect(chunks.allSatisfy { $0.count <= 244 })
        }
    }

    @Test func chatLinesAreCutAtWordsWithinTheGameLimit() {
        let text = Array(repeating: "¿Alguien para la mazmorra?", count: 30).joined(separator: " ")
        let parts = VozKeyProtocol.textMessages(text, maxChars: VozKeyProtocol.chatMaxChars)
        #expect(parts.count > 2)
        #expect(parts.joined() == text)
        #expect(parts.allSatisfy { $0.count <= VozKeyProtocol.chatMaxChars })
        for p in parts.dropLast() { #expect(p.last == " ") }
    }

    @Test func shortChatLineIsUntouched() {
        #expect(VozKeyProtocol.textMessages("Sí, ñam", maxChars: 255) == ["Sí, ñam"])
    }
}
