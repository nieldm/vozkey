import Foundation
import Testing
@testable import VozKey

@MainActor
struct CommandLogTests {
    @Test func keepsTheNewestFirstUpToTheLimitAndSurvivesARestart() {
        let storage = InMemoryStorage()
        let log = CommandLog(storage: storage)
        for i in 0..<(CommandLog.limit + 5) { log.record(CommandCandidate(text: "frase \(i)", outcome: .text)) }
        #expect(log.entries.count == CommandLog.limit)
        #expect(log.entries.first?.text == "frase \(CommandLog.limit + 4)")
        #expect(CommandLog(storage: storage).entries == log.entries)
        log.clear()
        #expect(CommandLog(storage: storage).entries.isEmpty)
    }

    @Test func recordsNothingWhenOff() {
        let log = CommandLog(storage: InMemoryStorage())
        log.enabled = false
        log.record(CommandCandidate(text: "publicar", outcome: .ran(["publicar"])))
        #expect(log.entries.isEmpty)
    }

    @Test func aLineSaysWhatWasHeardAndWhatBecameOfIt() {
        let entry = CommandCandidate(heard: "NBR", text: "NBR", seconds: 0.8, outcome: .text)
        #expect(entry.line.hasSuffix("0.8 s · NBR ⇢ NBR · texto"))
        #expect(CommandCandidate.Outcome.noPause(["publicar"]).word == "sin pausa: publicar")
    }
}
