import Foundation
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
        #expect(VoiceCommand.parse("me equivoqué cancelar")?.command == .clear)
        #expect(VoiceCommand.parse("otra vez, cancela.")?.command == .clear)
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

struct VoiceCommandKeysAndTargetsTests {
    @Test func keys() {
        let r = VoiceCommand.parse("hola Intro.")
        #expect(r?.command == .key(.enter) && r?.before == "hola")
        #expect(VoiceCommand.parse("Escape")?.command == .key(.escape))
    }

    @Test func switchCommand() {
        let r = VoiceCommand.parse("nos vemos, cambiar a la Deck.")
        #expect(r?.command == .switchTo("la Deck"))
        #expect(r?.before == "nos vemos")
        #expect(VoiceCommand.parse("Cambia al Mac")?.command == .switchTo("Mac"))
    }

    @Test func resolveTargets() throws {
        func t(_ id: UInt8, _ name: String) throws -> VozKeyProtocol.Target {
            var b = [UInt8](repeating: 0, count: 28)
            b[0] = id; b[1] = 1
            b.replaceSubrange(11..<(11 + name.utf8.count), with: Array(name.utf8))
            return try VozKeyProtocol.Target(Data(b))
        }
        let list = [try t(0, "Mac"), try t(1, "Steam Deck"), try t(2, "")]
        #expect(VoiceCommand.resolve("mac", in: list) == 0)
        #expect(VoiceCommand.resolve("la Deck", in: list) == 1)
        #expect(VoiceCommand.resolve("Todos", in: list) == VozKeyProtocol.broadcastTarget)
        #expect(VoiceCommand.resolve("hueco tres", in: list) == 2)
        #expect(VoiceCommand.resolve("tele", in: list) == nil)
    }
}

struct VoiceCommandHighlightTests {
    @Test func spans() {
        #expect(VoiceCommand.match("hola enviar.")?.span == 5..<11)
        #expect(VoiceCommand.match("  ¿Vamos? cambiar a la Deck")?.span == 10..<27)
        #expect(VoiceCommand.match("Intro")?.span == 0..<5)
        #expect(VoiceCommand.match("hola") == nil)
    }

    @Test func chainAtEnd() {
        let r = VoiceCommand.parseChain("Haz estos cambios intro enviar", shortcuts: [])
        #expect(r?.commands == [.key(.enter), .send])
        #expect(r?.before == "Haz estos cambios")
        #expect(r?.span == 18..<30)
    }

    @Test func chainStopsAtSwitchAndClear() {
        #expect(VoiceCommand.parseChain("hola cambiar a Mac intro", shortcuts: [])?.commands == [.switchTo("Mac intro")])
        #expect(VoiceCommand.parseChain("hola cambiar a Mac", shortcuts: [])?.commands == [.switchTo("Mac")])
        #expect(VoiceCommand.parseChain("hola borrar enviar", shortcuts: [])?.commands == [.send])
        #expect(VoiceCommand.parseChain("hola intro escape", shortcuts: [])?.commands == [.key(.enter), .key(.escape)])
    }

    /// After stopping, a command that took the whole text reports what it did, not "No se oyó nada".
    @Test func doneMessageSaysWhatTheCommandDid() {
        #expect(VoiceCommand.send.doneMessage == "Enviado")
        #expect(VoiceCommand.clear.doneMessage == "Borrado")
        #expect(VoiceCommand.key(.enter).doneMessage == "Enviado")
    }

    @Test func procesa_firstTakesTheRestAsTheQuestion() {
        let phrases = BuiltinCommand.allCases.reduce(into: [BuiltinCommand: [String]]()) { $0[$1] = $1.defaultPhrases }
        let lexicon = CommandLexicon(phrases: phrases, grammars: [.spanish])
        #expect(VoiceCommand.question(in: "Procesa, suma dos más dos.", lexicon: lexicon) == "suma dos más dos")
        #expect(VoiceCommand.question(in: "procesa", lexicon: lexicon) == "")
        #expect(VoiceCommand.question(in: "la pregunta es si vienes", lexicon: lexicon) == nil)
        #expect(VoiceCommand.askSpan(in: "  Procesa, suma", lexicon: lexicon) == 2..<9)
        #expect(VoiceCommand.parse("procesa", lexicon: lexicon) == nil) // not a command at the end
    }
}
