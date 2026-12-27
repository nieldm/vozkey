import Foundation
import Testing
@testable import VozKey

struct SendPauseTests {
    private let start = ContinuousClock.now
    private func pause() -> SendPause {
        var pause = SendPause()
        pause.heard(at: start)
        return pause
    }

    @Test func aPauseAfterTheLastWordSends() {
        #expect(!pause().isOver("abre Safari", busy: false, length: .seconds(2), now: start + .milliseconds(1900)))
        #expect(pause().isOver("abre Safari", busy: false, length: .seconds(2), now: start + .seconds(2)))
    }

    @Test func eachWordStartsThePauseAgain() {
        var pause = pause()
        pause.heard(at: start + .seconds(1))
        #expect(!pause.isOver("abre Safari en", busy: false, length: .seconds(2), now: start + .seconds(2)))
    }

    @Test func nothingHeardOrStillTalkingSendsNothing() {
        #expect(!pause().isOver(" \n", busy: false, length: .seconds(2), now: start + .seconds(9)))
        #expect(!pause().isOver("abre", busy: true, length: .seconds(2), now: start + .seconds(9)))
    }

    @Test func localModelsWaitLessSinceTheyAlreadyWaitedForThePhrase() {
        #expect(SendPause.length(for: .apple) == .seconds(2))
        #expect(SpeechModel.allCases.filter { $0 != .apple }.allSatisfy { SendPause.length(for: $0) < .seconds(2) })
    }
}
