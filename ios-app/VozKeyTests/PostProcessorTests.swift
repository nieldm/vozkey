import Testing
@testable import VozKey

struct PostProcessorTests {
    @Test func collapsesRepeats() {
        #expect(PostProcessor.collapseRepeats("que que tal el el raid") == "que tal el raid")
        #expect(PostProcessor.collapseRepeats("Hola hola hola") == "Hola")
        #expect(PostProcessor.collapseRepeats("ella la vio") == "ella la vio")
        #expect(PostProcessor.collapseRepeats("1 1 2") == "1 2")
    }

    @Test func dropsAThinkingBlockBeforeTheText() {
        #expect(PostProcessor.dropThinking("<think>\nhmm\n</think>\n\n¿Qué tal?") == "¿Qué tal?")
        #expect(PostProcessor.dropThinking(" Hola. ") == "Hola.")
    }

    @Test func placeholdersRoundTrip() {
        let email = Abbreviation(phrases: ["mi email"], text: "yo@example.com")
        let p = Placeholders.protect("manda a mi email y a mi email", [email])
        #expect(p.text == "manda a [[A0]] y a [[A1]]")
        #expect(p.restore("Manda a [[A0]] y a [[A1]].") == "Manda a yo@example.com y a yo@example.com.")
    }

    @Test func rejectsAnswersAndLostPlaceholders() {
        #expect(PostProcessor.plausible("¿Qué tal el raid?", from: "que tal el raid", placeholders: 0))
        #expect(!PostProcessor.plausible("Manda a ti.", from: "manda a [[A0]]", placeholders: 1))
        #expect(!PostProcessor.plausible("Claro, aquí tienes una respuesta larga sobre raids y mazmorras.", from: "qué tal", placeholders: 0))
        #expect(!PostProcessor.plausible("", from: "hola", placeholders: 0))
        #expect(!PostProcessor.plausible("Hola, qué tal.\n[[A0]]", from: "hola que tal", placeholders: 0))
        #expect(!PostProcessor.plausible("Hola,\nqué tal.", from: "hola que tal", placeholders: 0))
        #expect(!PostProcessor.plausible("¿Qué tal el de hoy?", from: "eh que tal el raid de hoy", placeholders: 0))
        #expect(PostProcessor.plausible("¿Qué tal el raid de hoy?", from: "eh que tal el raid de hoy", placeholders: 0))
    }

    /// MLX on the GPU ends the app in the background.
    @Test func inTheBackgroundAppleTakesOverFromALocalModel() {
        var inFront = true
        let p = PostProcessor(storage: InMemoryStorage(), inFront: { inFront })
        p.model = .qwen3
        #expect(p.runnable == .qwen3)
        inFront = false
        #expect(p.runnable == .apple)
        #expect(p.model == .qwen3)
    }

    @Test func disabledOnlyExpandsAbbreviations() async {
        let p = PostProcessor(storage: InMemoryStorage())
        p.enabled = false
        let email = Abbreviation(phrases: ["mi email"], text: "yo@example.com")
        #expect(await p.process("que que mi email", abbreviations: [email]) == "que que yo@example.com")
    }
}
