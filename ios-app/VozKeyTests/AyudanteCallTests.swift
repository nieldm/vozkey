import Foundation
import Testing
@testable import VozKey

struct AyudanteCallTests {
    /// A Llamada whose answers are «eco: …», each read at once.
    final class Line {
        let call = AyudanteCall(ayudante: Ayudante(model: ScriptedToolModel([])))
        var asked: [String] = [], said: [String] = []
        var hold = false

        init() {
            call.answer = { [unowned self] text in
                asked.append(text)
                while hold { try? await Task.sleep(for: .milliseconds(5)); if Task.isCancelled { break } }
                return "eco: \(text)"
            }
            call.reply = { [unowned self] in said.append($0) }
        }

        func settle(_ done: () -> Bool) async {
            for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(5)) }
        }
    }

    @Test func talksWithoutTheName() async {
        let line = Line()
        line.call.start()
        await line.call.say("abre Safari")
        await line.call.say("VozKey, y ahora Notas")
        await line.settle { line.said.count == 2 }
        #expect(line.asked == ["abre Safari", "y ahora Notas"])
        #expect(line.said == ["eco: abre Safari", "eco: y ahora Notas"])
        #expect(line.call.call?.lines.filter(\.fromUser).count == 2)
        #expect(line.call.call?.waiting == false)
    }

    @Test func nothingIsAskedWithoutALlamada() async {
        let line = Line()
        await line.call.say("abre Safari")
        #expect(line.asked.isEmpty)
    }

    @Test func anAnswerAfterHangingUpIsNotSaid() async {
        let line = Line()
        line.hold = true
        line.call.start()
        await line.call.say("abre Safari")
        await line.settle { line.asked.count == 1 }
        line.call.hangUp()
        line.hold = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(line.said.isEmpty)
        #expect(line.call.call == nil)
        #expect(line.call.ayudante.pending == nil)
        // The next Llamada works and starts empty.
        line.call.start()
        #expect(line.call.call?.lines.isEmpty == true)
        await line.call.say("hola")
        await line.settle { !line.said.isEmpty }
        #expect(line.said == ["eco: hola"])
    }

    @Test func theLlamadaRemembersPastTwoMinutes() {
        var memory = AyudanteMemory()
        let start = Date.now
        memory.held = true
        memory.add("abre Notas", "Hecho", steps: [], now: start)
        #expect(memory.question("ciérralo", now: start + 600).contains("abre Notas"))
        memory.held = false
        #expect(memory.question("ciérralo", now: start + 600) == "ciérralo")
    }

    @Test func theRegistryGivesTheAppsLlamada() {
        let registry = PluginRegistry(plugins: [], store: PluginStore(storage: InMemoryStorage()), storage: InMemoryStorage(),
                                      secrets: { _ in InMemorySecretStore() })
        let call = AyudanteCall(ayudante: Ayudante(model: ScriptedToolModel([])))
        registry.appCall = call
        #expect(registry.activeCall == nil)
        call.start()
        #expect(registry.activeCall === call)
        call.hangUp()
        #expect(registry.activeCall == nil)
    }
}
