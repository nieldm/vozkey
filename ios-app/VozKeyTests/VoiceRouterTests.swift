import Foundation
import Testing
@testable import VozKey

/// Which voice says each answer: Kitten in Spanish once it is chosen and downloaded, the system voice otherwise and
/// for whatever Kitten could not say; Cortar lets whoever waited go on.
struct VoiceRouterTests {
    private final class FakeSystem: Speaker {
        var said: [String] = []
        var voices: [PluginVoice?] = []
        func speak(_ text: String, rate: Double, voice: PluginVoice?) {
            said.append(text)
            voices.append(voice)
        }
    }

    private final class FakeKitten: KittenSpeaking {
        var said: [(text: String, voice: KittenVoice, speed: Double)] = []
        var failure: KittenFailure?
        /// Until `stop`, as a long answer would.
        var holds = false
        private var held: CheckedContinuation<Void, Never>?

        func say(_ text: String, voice: KittenVoice, speed: Double) async throws(KittenFailure) {
            said.append((text, voice, speed))
            if holds { await withCheckedContinuation { held = $0 } }
            if let failure { throw failure }
        }

        func stop() {
            held?.resume()
            held = nil
        }
    }

    private struct Setup {
        let system = FakeSystem()
        let kitten = FakeKitten()
        let settings = VoiceSettings(storage: InMemoryStorage())
        let router: VoiceRouter

        init(language: String = "es-ES", ready: Bool = true, engine: VoiceEngine = .kitten) {
            settings.engine = engine
            router = VoiceRouter(system: system, kitten: kitten, settings: settings,
                                 locale: { Locale(identifier: language) }, kittenReady: { ready })
        }
    }

    @Test func kittenSaysASpanishAnswerInTheChosenVoiceAtTheRateAsSpeed() async {
        let setup = Setup()
        setup.settings.kittenVoice = .mateo
        await setup.router.speakToEnd("Son las dos", rate: 1.3)
        #expect(setup.kitten.said.map(\.text) == ["Son las dos"])
        #expect(setup.kitten.said.first?.voice == .mateo)
        #expect(setup.kitten.said.first?.speed == 1.3)
        #expect(setup.system.said.isEmpty)
        #expect(!setup.router.speaking)
    }

    @Test func theSystemVoiceSaysItInEnglishWithoutTheModelOrWhenItIsChosen() async {
        for setup in [Setup(language: "en-US"), Setup(ready: false), Setup(engine: .system)] {
            await setup.router.speakToEnd("Hello", rate: 1)
            #expect(setup.system.said == ["Hello"])
            #expect(setup.kitten.said.isEmpty)
        }
    }

    @Test func whatKittenCouldNotSayTheSystemVoiceSaysAndTheFailureShows() async {
        let setup = Setup()
        setup.kitten.failure = KittenFailure(unsaid: "Segunda frase.", reason: "No cargó")
        await setup.router.speakToEnd("Primera frase. Segunda frase.", rate: 1)
        #expect(setup.system.said == ["Segunda frase."])
        #expect(setup.router.kittenFailure == "No cargó")

        setup.kitten.failure = nil
        await setup.router.speakToEnd("Otra", rate: 1)
        #expect(setup.router.kittenFailure == nil)
        #expect(setup.system.said == ["Segunda frase."])
    }

    @Test func cortarLetsWhoeverWaitedGoOnAndTheSystemVoiceSaysNothingAfter() async {
        let setup = Setup()
        setup.kitten.holds = true
        setup.kitten.failure = KittenFailure(unsaid: "todo", reason: "cortado")
        let waiting = Task { await setup.router.speakToEnd("Una respuesta larga", rate: 1) }
        while setup.kitten.said.isEmpty { await Task.yield() }
        #expect(setup.router.speaking)
        setup.router.stop()
        await waiting.value
        #expect(!setup.router.speaking)
        #expect(setup.system.said.isEmpty)
    }

    @Test func aLongFirstSentenceIsCutAtItsFirstCommaAndTheRestGoesBySentence() {
        let long = "Mateo terminó la tarea que le pediste, revisó los tests y dejó el commit listo para que lo mires"
        #expect(long.count > KittenSpeaker.longFirstSentence)
        #expect(KittenSpeaker.pieces(of: long + ". ¿Algo más?") == [
            "Mateo terminó la tarea que le pediste,", "revisó los tests y dejó el commit listo para que lo mires.", "¿Algo más?",
        ])
        #expect(KittenSpeaker.pieces(of: "Hola, Pedro. Son las dos.") == ["Hola, Pedro.", "Son las dos."])
        #expect(KittenSpeaker.pieces(of: "Hice el commit y el push a main; los tests pasan.") == [
            "Hice el commit y el push a main;", "los tests pasan.",
        ])
        #expect(KittenSpeaker.pieces(of: String(repeating: "palabra ", count: 20)) == [String(repeating: "palabra ", count: 20)])
        #expect(KittenSpeaker.pieces(of: "  ").isEmpty)
    }

    /// Each list name in Kitten's voice of its gender: Sofía as Sofia, Diego as Pablo; any other name in the chosen one.
    @Test func anAgentesNameGetsKittensVoiceOfItsGender() async {
        let setup = Setup()
        setup.settings.kittenVoice = .elena
        let expected: [String: KittenVoice] = ["Sofía": .sofia, "Elena": .elena, "Mateo": .mateo, "Diego": .pablo, "Lucía": .elena, "Hugo": .pablo]
        for (name, kitten) in expected {
            await setup.router.speakToEnd("Hola", rate: 1, voice: HcNewAgent.voice(of: name))
            #expect(setup.kitten.said.last?.voice == kitten, "\(name)")
        }
        for voice in HcNewAgent.voices.map(\.voice) {
            await setup.router.speakToEnd("Hola", rate: 1, voice: voice)
            let kitten = setup.kitten.said.last?.voice
            #expect(voice.gender == .female ? [.sofia, .elena].contains(kitten) : [.pablo, .mateo].contains(kitten))
        }
        await setup.router.speakToEnd("Hola", rate: 1, voice: HcNewAgent.voice(of: "tests"))
        #expect(setup.kitten.said.last?.voice == .elena)
        #expect(setup.router.name(of: .male(0)) == "Pablo")
    }

    /// With the system voice the Agente's voice goes to it as is, and it says it in a device voice of that gender.
    @Test func theSystemVoiceGetsTheAgentesVoiceAndPicksOneOfItsGender() async {
        for setup in [Setup(engine: .system), Setup(language: "en-US")] {
            await setup.router.speakToEnd("Hola", rate: 1, voice: HcNewAgent.voice(of: "Mateo"))
            await setup.router.speakToEnd("Mateo terminó", rate: 1)
            #expect(setup.system.voices == [.male(1), nil])
            #expect(setup.kitten.said.isEmpty)
            #expect(setup.router.name(of: .male(1)) == PluginVoice.male(1).name)
        }
        let device = [
            SystemVoice(identifier: "es.monica", language: "es-ES", gender: .female, quality: 1),
            SystemVoice(identifier: "es.jorge", language: "es-ES", gender: .male, quality: 1),
            SystemVoice(identifier: "es.jorge.enhanced", language: "es-ES", gender: .male, quality: 2),
            SystemVoice(identifier: "mx.juan", language: "es-MX", gender: .male, quality: 3),
            SystemVoice(identifier: "mx.paulina", language: "es-MX", gender: .female, quality: 1),
            SystemVoice(identifier: "en.samantha", language: "en-US", gender: .female, quality: 1),
            SystemVoice(identifier: "es.neutral", language: "es-ES", gender: nil, quality: 3),
        ]
        func pick(_ name: String, _ language: String) -> String? {
            HcNewAgent.voice(of: name).flatMap { SystemVoice.pick($0, language: language, among: device) }
        }
        // The region's voices first, the best one first; the variant goes round the ones there are.
        #expect(pick("Diego", "es-ES") == "es.jorge.enhanced")
        #expect(pick("Mateo", "es-ES") == "es.jorge")
        #expect(pick("Sofía", "es-ES") == "es.monica")
        #expect(pick("Elena", "es-ES") == "es.monica")
        #expect(pick("Sofía", "es-MX") == "mx.paulina")
        // No region's voice of that gender: one of the language's; no voice of the language: the default.
        #expect(pick("Diego", "es-AR") == "mx.juan")
        #expect(pick("Diego", "en-US") == nil)
        #expect(pick("Sofía", "en-US") == "en.samantha")
    }

    @Test func theChosenVoiceIsKeptBetweenLaunches() {
        let storage = InMemoryStorage()
        let settings = VoiceSettings(storage: storage)
        #expect(settings.engine == .system)
        #expect(settings.kittenVoice == .sofia)
        settings.engine = .kitten
        settings.kittenVoice = .elena
        let reopened = VoiceSettings(storage: storage)
        #expect(reopened.engine == .kitten)
        #expect(reopened.kittenVoice == .elena)
    }
}
