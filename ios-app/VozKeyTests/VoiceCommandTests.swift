import Testing
@testable import VozKey

struct VoiceCommandTests {
    @Test func sendAtEndWithPunctuation() {
        let r = VoiceCommand.parse("¿Alguien para la mazmorra? Enviar.")
        #expect(r?.command == .send)
        #expect(r?.before == "¿Alguien para la mazmorra?")
    }

    @Test func sendAfterComma() {
        #expect(VoiceCommand.parse("hola a todos, enviar")?.before == "hola a todos")
    }

    @Test func clear() {
        #expect(VoiceCommand.parse("esto no vale borrar")?.command == .clear)
    }

    @Test func commandAlone() {
        let r = VoiceCommand.parse(" Enviar ")
        #expect(r?.command == .send && r?.before == "")
    }

    @Test func notAtEndIsText() {
        #expect(VoiceCommand.parse("voy a enviar un mensaje") == nil)
        #expect(VoiceCommand.parse("reenviar") == nil)
        #expect(VoiceCommand.parse("") == nil)
    }
}
