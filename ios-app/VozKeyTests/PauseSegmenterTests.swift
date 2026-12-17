import Foundation
import Testing
@testable import VozKey

struct PauseSegmenterTests {
    let rate = PauseSegmenter.sampleRate
    let chunk = 1600 // 0.1 s, about what the mic tap delivers

    func speech(_ seconds: Double) -> [[Float]] {
        Array(repeating: (0..<chunk).map { sin(Float($0) * 0.3) * 0.2 }, count: Int(seconds * 10))
    }

    func silence(_ seconds: Double) -> [[Float]] {
        Array(repeating: [Float](repeating: 0, count: chunk), count: Int(seconds * 10))
    }

    func feed(_ s: inout PauseSegmenter, _ chunks: [[Float]]) -> [[Float]] {
        chunks.compactMap { s.append($0) }
    }

    @Test func aPauseAfterSpeechEndsAPhrase() {
        var s = PauseSegmenter()
        let phrases = feed(&s, speech(1) + silence(1) + speech(1) + silence(1))
        #expect(phrases.count == 2)
        #expect(s.flush() == nil)
    }

    @Test func aShortGapInsideSpeechDoesNotCut() {
        var s = PauseSegmenter()
        #expect(feed(&s, speech(1) + silence(0.3) + speech(1)).isEmpty)
        #expect(s.flush() != nil)
    }

    @Test func silenceAndClicksAreNotPhrases() {
        var s = PauseSegmenter()
        #expect(feed(&s, silence(3) + speech(0.1) + silence(1)).isEmpty)
        #expect(s.flush() == nil)
    }

    @Test func longSilenceBeforeSpeechIsTrimmed() throws {
        var s = PauseSegmenter()
        let phrase = try #require(feed(&s, silence(5) + speech(1) + silence(1)).first)
        #expect(phrase.count < rate * 3)
    }

    @Test func aLongPhraseIsCutWithoutAPause() {
        var s = PauseSegmenter()
        #expect(feed(&s, speech(30)).count == 1)
    }

    /// The mic runs without gain: quiet speech over a quieter room still makes phrases.
    @Test func quietSpeechOverRoomNoiseIsHeard() {
        var s = PauseSegmenter()
        let room = { (n: Int) in Array(repeating: (0..<chunk).map { _ in Float.random(in: -0.003...0.003) }, count: n) }
        let quiet = speech(1).map { $0.map { $0 / 20 } } // RMS about 0.007
        #expect(feed(&s, room(20) + quiet + room(10)).count == 1)
    }
}
