import Foundation
import Testing
@testable import VozKey

/// Kitten speaks as kittenml does: for every reference sentence, the frames per token and the length of the audio
/// that scripts/kitten/reference.py recorded (voice Sofia, speed 1).
/// The model files come from the Mac's cache (scripts/build-onnxruntime.sh downloads them).
struct KittenSynthesizerTests {
    private final class Token {}

    nonisolated static let folder = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"]
        .map { URL(filePath: $0).appending(path: "Library/Caches/vozkey/kitten-model") }
        .flatMap { folder in
            [KittenSynthesizer.modelFile, KittenSynthesizer.voicesFile, KittenSynthesizer.vocabFile]
                .allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) } ? folder : nil
        }

    private struct Reference: Decodable {
        struct Case: Decodable {
            let id: String
            let text: String
            let chunks: [Chunk]
            let samples: Int
        }

        struct Chunk: Decodable {
            let durations: [Int64]
        }

        let voice: String
        let speed: Double
        let cases: [Case]
    }

    @Test(.enabled(if: folder != nil, "Sin el modelo de Kitten en ~/Library/Caches/vozkey/kitten-model"))
    func everyReferenceSentenceLastsWhatKittenmlGave() throws {
        let url = try #require(Bundle(for: Token.self).url(forResource: "KittenSpanishReference", withExtension: "json"))
        let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
        let voice = try #require(KittenVoice(rawValue: reference.voice))
        let synthesizer = try KittenSynthesizer(folder: try #require(Self.folder))
        var differences: [String] = []
        var seconds: [Double] = []
        for item in reference.cases {
            let start = ContinuousClock.now
            let audio = try synthesizer.audio(of: item.text, voice: voice, speed: reference.speed)
            seconds.append((ContinuousClock.now - start) / .seconds(1))
            if audio.durations != item.chunks.map(\.durations) || audio.samples.count != item.samples {
                differences.append("\(item.id): \(audio.samples.count) samples (kittenml \(item.samples)), "
                    + "durations \(audio.durations == item.chunks.map(\.durations) ? "same" : "differ")")
            }
            #expect(audio.samples.allSatisfy { abs($0) <= 1 })
        }
        let audioSeconds = Double(reference.cases.reduce(0) { $0 + $1.samples }) / Double(KittenSynthesizer.sampleRate)
        print("Kitten: \(reference.cases.count) sentences, \(String(format: "%.2f", seconds.reduce(0, +))) s for "
            + "\(String(format: "%.1f", audioSeconds)) s of audio; slowest \(String(format: "%.3f", seconds.max() ?? 0)) s")
        #expect(reference.cases.count == 43)
        #expect(differences.isEmpty, "\(differences.count) differ:\n\(differences.joined(separator: "\n"))")
    }

    @Test(.enabled(if: folder != nil, "Sin el modelo de Kitten en ~/Library/Caches/vozkey/kitten-model"))
    func withoutTheStartPauseTheAudioIsShorterAndFasterSpeechIsShorterStill() throws {
        let synthesizer = try KittenSynthesizer(folder: try #require(Self.folder))
        let normal = try synthesizer.audio(of: "Así sueno.", voice: .pablo, speed: 1)
        let cut = try synthesizer.audio(of: "Así sueno.", voice: .pablo, speed: 1, keepStart: false)
        let fast = try synthesizer.audio(of: "Así sueno.", voice: .pablo, speed: 1.5)
        #expect(cut.samples.count < normal.samples.count)
        #expect(fast.samples.count < normal.samples.count)
    }

    @Test(.enabled(if: folder != nil, "Sin el modelo de Kitten en ~/Library/Caches/vozkey/kitten-model"))
    func theSpeakerReturnsWhenAllIsSaidAndStopCutsItShort() async throws {
        let folder = try #require(Self.folder)
        let text = "Así sueno. Y esta es la segunda frase."
        let synthesizer = try KittenSynthesizer(folder: folder)
        let pieces = KittenSpeaker.pieces(of: text)
        let samples = try pieces.enumerated().reduce(0) { total, piece in
            total + (piece.offset > 0 ? KittenSynthesizer.gap : 0)
                + (try synthesizer.audio(of: piece.element, voice: .elena, speed: 1, keepStart: piece.offset == 0).samples.count)
        }
        let seconds = Double(samples) / Double(KittenSynthesizer.sampleRate)
        let speaker = KittenSpeaker(folder: { folder })

        let start = ContinuousClock.now
        try await speaker.say(text, voice: .elena, speed: 1)
        let said = (ContinuousClock.now - start) / .seconds(1)
        #expect(pieces.count == 2)
        #expect(said >= seconds * 0.95 && said < seconds + 2, "\(said) s for \(seconds) s of audio")

        let long = Task { try await speaker.say(String(repeating: "Esta frase es larga y se corta. ", count: 8), voice: .elena, speed: 1) }
        try await Task.sleep(for: .milliseconds(800))
        let cut = ContinuousClock.now
        speaker.stop()
        try await long.value
        #expect(ContinuousClock.now - cut < .milliseconds(500))
    }
}
