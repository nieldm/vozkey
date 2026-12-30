import AVFoundation
import Synchronization

/// Kitten could not say all of a text: what was left unsaid, for the system voice, and why.
nonisolated struct KittenFailure: Error, Equatable {
    let unsaid: String
    let reason: String
}

/// Says text with Kitten. The voice is chosen per call, so each answer may have its own.
protocol KittenSpeaking: AnyObject {
    /// Returns once `text` is said, or stopped; throws with what it could not say.
    func say(_ text: String, voice: KittenVoice, speed: Double) async throws(KittenFailure)
    /// Stops at once; `say` returns.
    func stop()
}

/// Kitten on the iPhone: the model loads with the first answer, and each answer is said sentence by sentence,
/// the next one synthesized while the one before plays, with no gap between them but kittenml's 0.15 s.
final class KittenSpeaker: KittenSpeaking {
    /// A first sentence longer than this is cut at its first comma or pause, so the voice starts sooner: on the
    /// iPhone Kitten takes about 36 ms plus 65 ms per second of audio, and 40 characters are about 3 s.
    static let longFirstSentence = 40
    private let folder: () -> URL?
    private var playback: KittenPlayback?

    init(folder: @escaping () -> URL? = { Libraries.kitten.folder(for: .nano) }) {
        self.folder = folder
    }

    func say(_ text: String, voice: KittenVoice, speed: Double) async throws(KittenFailure) {
        guard let folder = folder() else { throw KittenFailure(unsaid: text, reason: String(localized: "El modelo no está descargado")) }
        let pieces = Self.pieces(of: text)
        let playback = KittenPlayback(turn: SpokenAudio.newTurn())
        self.playback?.stop()
        self.playback = playback
        defer { if self.playback === playback { self.playback = nil } }
        var said = 0
        do {
            // The engine starts while the first piece is synthesized, not after it.
            async let started: Void = playback.start()
            for (index, piece) in pieces.enumerated() where !Task.isCancelled && !playback.stopped {
                let samples = try await KittenModels.shared.samples(of: piece, voice: voice, speed: speed, keepStart: index == 0, folder: folder)
                if said == 0 { try await started }
                playback.schedule(said == 0 ? samples : Array(repeating: 0, count: KittenSynthesizer.gap) + samples)
                said = index + 1
            }
        } catch {
            await playback.drain()
            await playback.finish()
            throw KittenFailure(unsaid: pieces[said...].joined(separator: " "), reason: error.localizedDescription)
        }
        await playback.drain()
        await playback.finish()
    }

    func stop() { playback?.stop() }

    /// The text in the pieces it is said in: its sentences, and a long first one cut after its first comma or pause.
    static func pieces(of text: String) -> [String] {
        var sentences = KittenTokenizer.sentences(text)
        guard let first = sentences.first, first.count > longFirstSentence else { return sentences }
        let chars = Array(first)
        guard let cut = chars.indices.dropLast().first(where: { ",;:—".contains(chars[$0]) && chars[$0 + 1].isWhitespace }) else {
            return sentences
        }
        let head = String(chars[...cut])
        let tail = String(chars[(cut + 1)...]).trimmingCharacters(in: .whitespaces)
        sentences.replaceSubrange(0...0, with: [head, tail].filter { !$0.isEmpty })
        return sentences
    }
}

/// One answer's audio: an engine with a player of 24 kHz mono samples, which holds the audio session from `start`
/// to `finish`. Everything that touches the engine runs on `SpokenAudio.queue`.
nonisolated final class KittenPlayback: @unchecked Sendable {
    private static let format = AVAudioFormat(standardFormatWithSampleRate: Double(KittenSynthesizer.sampleRate), channels: 1)!

    private struct State {
        var scheduled = 0
        var played = 0
        /// Seconds of audio scheduled, to give up waiting if the engine never says they were played.
        var seconds = 0.0
        var stopped = false
        var waiter: CheckedContinuation<Void, Never>?
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let turn: Int
    private let state = Mutex(State())

    init(turn: Int) { self.turn = turn }

    var stopped: Bool { state.withLock(\.stopped) }

    /// Takes the audio session and starts the engine.
    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            SpokenAudio.queue.async { [self] in
                SpokenAudio.take(turn)
                engine.attach(player)
                if SpokenAudio.muted { player.volume = 0 }
                do {
                    try engine.connectNode(player, to: engine.mainMixerNode, format: Self.format)
                    try engine.start()
                    try player.playAudio()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Plays `samples` after what was scheduled before.
    func schedule(_ samples: [Float]) {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        state.withLock {
            $0.scheduled += 1
            $0.seconds += Double(samples.count) / Self.format.sampleRate
        }
        nonisolated(unsafe) let scheduled = buffer
        #if DEBUG
        let frames = samples.count, ready = DispatchTime.now().uptimeNanoseconds
        #endif
        SpokenAudio.queue.async { [self] in
            player.scheduleBuffer(scheduled, completionCallbackType: .dataPlayedBack) { [self] _ in played() }
            #if DEBUG
            Self.onScheduled?(frames, ready, DispatchTime.now().uptimeNanoseconds)
            #endif
        }
    }

    #if DEBUG
    /// For `KittenBench`: each buffer once the player has it, with its frames and the uptime (ns) it was
    /// ready and scheduled at. Called on `SpokenAudio.queue`.
    nonisolated(unsafe) static var onScheduled: (@Sendable (_ frames: Int, _ ready: UInt64, _ scheduled: UInt64) -> Void)?
    #endif

    /// Returns once everything scheduled was played, or on `stop`.
    func drain() async {
        let limit = state.withLock(\.seconds) + 2
        let watchdog = Task { [self] in
            try await Task.sleep(for: .seconds(limit))
            stop()
        }
        defer { watchdog.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let done = state.withLock { state in
                    if state.stopped || state.played >= state.scheduled { return true }
                    state.waiter = continuation
                    return false
                }
                if done { continuation.resume() }
            }
        } onCancel: {
            stop()
        }
    }

    /// Silence at once; whoever waits in `drain` goes on.
    func stop() {
        let waiter = state.withLock { state in
            state.stopped = true
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume()
        SpokenAudio.queue.async { [self] in player.stop() }
    }

    /// Stops the engine and lets the audio session go.
    func finish() async {
        await withCheckedContinuation { continuation in
            SpokenAudio.queue.async { [self] in
                player.stop()
                engine.stop()
                SpokenAudio.release(turn)
                continuation.resume()
            }
        }
    }

    private func played() {
        let waiter = state.withLock { state -> CheckedContinuation<Void, Never>? in
            state.played += 1
            guard state.played >= state.scheduled else { return nil }
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume()
    }
}
