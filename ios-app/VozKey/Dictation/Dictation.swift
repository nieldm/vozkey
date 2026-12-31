import AVFoundation
import Foundation
import Observation
import Speech

/// On-device dictation with SpeechAnalyzer or a local model. Text never leaves the phone except to the board.
@Observable
final class Dictation {
    enum Phase: Equatable {
        case idle
        case preparing   // permissions, model download
        case listening
        case finishing
    }

    private(set) var phase: Phase = .idle
    /// Finalized text so far plus the current volatile guess, for the live preview.
    private(set) var finalized = ""
    private(set) var volatile = ""
    private(set) var lastError: String?
    /// The last command run in this dictation. It took the text, so an empty stop is not silence.
    private(set) var lastCommand: VoiceCommand?
    /// Recent mic levels, oldest first, each 0 (silence) to 1 (loud), for the waveform.
    private(set) var levels: [Float] = []
    /// Time from releasing the mic to the final text, for the last dictation.
    private(set) var lastLatency: (model: SpeechModel, duration: Duration)?

    private let engine = AVAudioEngine()
    private let sound = CommandSound()
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    /// Model in use for this dictation, and the mic audio for a local one.
    private var model = SpeechModel.apple
    private var samplesContinuation: AsyncStream<[Float]>.Continuation?
    private var samplesTask: Task<Void, Never>?

    var transcript: String { finalized + volatile }
    /// Parakeet and Whisper hear speech whose phrase is not transcribed yet: the user is talking.
    private(set) var speaking = false { didSet { pause.heard() } }
    /// Parakeet or Whisper is writing a phrase.
    private var transcribing = false
    private var pause = SendPause()
    /// A pause is being sent (`sendPause`).
    private var closingPhrase = false
    /// Final results of Apple's recognizer so far, to know when `finalize` gave one.
    private var finals = 0
    /// A segment still being recognized when `discard` ran: dropped when it is final.
    private var dropNextSegment = false

    /// Borrar in a Llamada: forgets what was heard so far and keeps listening, with no command and no Historial.
    func discard() {
        guard phase == .listening else { return }
        dropNextSegment = !volatile.isEmpty
        finalized = ""
        volatile = ""
        // That segment ends here, so what is said next is not dropped with it.
        if dropNextSegment, let analyzer { Task { try? await analyzer.finalize(through: nil) } }
    }

    /// Whether a phrase said at the start of a dictation opens a Llamada («llamar a Pedro»):
    /// it then runs at once, as a command, with no «publicar».
    var opensCall: (String) -> Bool = { _ in false }

    /// Called when a finalized segment ends in a spoken command, with the text heard before it.
    /// That text is removed from the transcript; listening continues.
    var onCommand: (([VoiceCommand], String) -> Void)?
    /// Called with each mic buffer while listening. The Live Activity hangs from it and not from a view,
    /// since views may stop updating in the background.
    var onSound: (() -> Void)?
    /// Whether a pause sends what was heard (in a Llamada), and who takes it. Listening continues.
    var pauseSends: () -> Bool = { false }
    var onPause: ((String) -> Void)?

    func start() async {
        guard phase == .idle else { return }
        phase = .preparing
        finalized = ""
        volatile = ""
        dropNextSegment = false
        lastError = nil
        lastCommand = nil
        speaking = false
        do {
            guard await AVAudioApplication.requestRecordPermission() else {
                throw DictationError.noMicrophone
            }
            model = DictationSettings.shared.model
            if model == .apple {
                try await startApple()
            } else {
                try await startLocal(model)
            }
        } catch {
            lastError = error.localizedDescription
            await teardown()
        }
    }

    /// Stops listening and returns the full transcript once every result is final.
    func stop() async -> String {
        guard phase == .listening else { return transcript }
        phase = .finishing
        let clock = ContinuousClock()
        let started = clock.now
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        inputContinuation?.finish()
        samplesContinuation?.finish()
        do {
            if let samplesTask {
                await samplesTask.value
            } else {
                try await analyzer?.finalizeAndFinishThroughEndOfInput()
            }
        } catch {
            lastError = error.localizedDescription
        }
        await resultsTask?.value
        lastLatency = (model, clock.now - started)
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        await teardown()
        return text
    }

    /// The user's words plus the Ayudante's name, so «VozKey, …» is heard as one word.
    private var vocabulary: [String] {
        let words = PostProcessor.shared.vocabulary
        return words.contains("VozKey") ? words : words + ["VozKey"]
    }

    /// Streams the mic to SpeechAnalyzer, which shows volatile text while you speak.
    private func startApple() async throws {
        let transcriber = DictationTranscriber(locale: DictationSettings.shared.language.locale, preset: .progressiveShortDictation)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationError.unsupportedLocale
        }

        try activateSession()

        let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        inputContinuation = continuation
        let converter = AnalyzerInputConverter(analyzerFormat: format)
        let input = engine.inputNode
        try Self.installTap(on: input, converter: converter, continuation: continuation, level: levelSink)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)
        self.analyzer = analyzer
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    self?.pause.heard()
                    if result.isFinal {
                        self?.finals += 1
                        if self?.dropNextSegment == true {
                            self?.dropNextSegment = false
                            self?.volatile = ""
                            continue
                        }
                        self?.volatile = ""
                        self?.add(text)
                    } else {
                        self?.volatile = text
                    }
                }
            } catch {
                self?.lastError = error.localizedDescription
            }
        }

        sound.attach(to: engine)
        engine.prepare()
        try engine.start()
        try await analyzer.start(inputSequence: inputs)
        phase = .listening
    }

    /// Loads the selected local model in the background, so the first dictation starts right away.
    func preload() async {
        let model = DictationSettings.shared.model
        guard model != .apple, let folder = ModelLibrary.shared.folder(for: model) else { return }
        _ = try? await LocalModels.shared.transcriber(for: model, at: folder)
    }

    /// Cuts the mic into phrases at pauses and transcribes each one while listening continues,
    /// so commands at the end of a phrase run right away, as they do with SpeechAnalyzer.
    private func startLocal(_ model: SpeechModel) async throws {
        guard let folder = ModelLibrary.shared.folder(for: model) else { throw DictationError.modelMissing(model) }
        let transcriber = try await LocalModels.shared.transcriber(for: model, at: folder)
        try activateSession()
        let input = engine.inputNode
        guard let converter = SampleConverter(from: input.outputFormat(forBus: 0)) else {
            throw DictationError.noAudioFormat
        }
        let overNoise = DictationSettings.shared.overNoise
        let language = DictationSettings.shared.language.code
        let vocabulary = vocabulary
        let (chunks, continuation) = AsyncStream<[Float]>.makeStream()
        samplesContinuation = continuation
        samplesTask = Task { [weak self] in
            var segmenter = PauseSegmenter(overNoise: overNoise)
            for await chunk in chunks {
                let phrase = segmenter.append(chunk)
                if self?.speaking != segmenter.inSpeech { self?.speaking = segmenter.inSpeech }
                if let phrase { await self?.transcribe(phrase, with: transcriber, language: language, vocabulary: vocabulary) }
            }
            if let rest = segmenter.flush() { await self?.transcribe(rest, with: transcriber, language: language, vocabulary: vocabulary) }
        }
        try Self.installTap(on: input, converter: converter, continuation: continuation, level: levelSink)
        sound.attach(to: engine)
        engine.prepare()
        try engine.start()
        phase = .listening
    }

    /// Hands each tap buffer's level to the main actor.
    private var levelSink: @Sendable (Float) -> Void {
        { [weak self] level in Task { @MainActor in self?.push(level) } }
    }

    private func push(_ level: Float) {
        levels.append(level)
        if levels.count > 40 { levels.removeFirst(levels.count - 40) }
        guard phase == .listening else { return }
        onSound?()
        // From the mic and not from a view or a timer, so it also works in the background.
        if !closingPhrase, pauseSends(), pause.isOver(transcript, busy: speaking || transcribing, length: SendPause.length(for: model, chosen: DictationSettings.shared.callPause)) {
            closingPhrase = true
            Task {
                await sendPause()
                closingPhrase = false
            }
        }
    }

    /// Closes the phrase with the mic on, which also runs a command it ends in, and hands over the text.
    private func sendPause() async {
        if let analyzer, !volatile.isEmpty {
            let before = finals
            try? await analyzer.finalize(through: nil)
            _ = try? await waitUntil(deadline: .now + .seconds(1)) { finals != before || phase != .listening }
            // No final text came: what is on the screen goes out, and its late final text is dropped.
            if finals == before, phase == .listening {
                finalized = transcript
                volatile = ""
                dropNextSegment = true
            }
        }
        // «Parar» or Colgar meanwhile: they take the text.
        guard phase == .listening else { return }
        let text = finalized.trimmingCharacters(in: .whitespacesAndNewlines)
        finalized = ""
        guard !text.isEmpty else { return }
        sound.play()
        onPause?(text)
    }

    private func transcribe(_ phrase: [Float], with transcriber: any BatchTranscriber, language: String?,
                            vocabulary: [String]) async {
        transcribing = true
        defer {
            transcribing = false
            pause.heard()
        }
        do {
            let heard = try await transcriber.transcribe(phrase, language: language, vocabulary: vocabulary)
            let text = VocabularyCorrection.correct(heard.trimmingCharacters(in: .whitespaces), vocabulary: vocabulary)
            guard !text.isEmpty else { return }
            add(text, separator: finalized.isEmpty || finalized.hasSuffix(" ") ? "" : " ",
                heard: heard == text ? nil : heard, seconds: Double(phrase.count) / Double(PauseSegmenter.sampleRate))
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: .defaultToSpeaker)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    /// Deshacer: puts back `text`, which a «VozKey borrar» took, before what was heard since.
    func restore(_ text: String) {
        guard phase == .listening, !text.isEmpty else { return }
        finalized = text + (finalized.isEmpty ? "" : " " + finalized)
    }

    /// Adds a finalized phrase, or runs the commands it holds (see `VoiceCommand.isolated`)
    /// with everything heard before them.
    private func add(_ segment: String, separator: String = "", heard: String? = nil, seconds: Double? = nil) {
        func log(_ outcome: CommandCandidate.Outcome) {
            CommandLog.shared.record(CommandCandidate(heard: heard, text: segment, seconds: seconds, outcome: outcome))
        }
        guard let (commands, head) = VoiceCommand.isolated(segment) else {
            if finalized.isEmpty, opensCall(segment) {
                log(.call)
                lastCommand = nil
                sound.play()
                onCommand?([], segment.trimmingCharacters(in: .whitespacesAndNewlines))
                return
            }
            let tail = VoiceCommand.parseChain(segment)?.commands.map { $0.phrase() }
            log(tail.map { .noPause($0) } ?? .text)
            finalized += separator + segment
            return
        }
        log(.ran(commands.map { $0.phrase() }))
        var before = (finalized + (head.isEmpty ? "" : separator + head)).trimmingCharacters(in: .whitespacesAndNewlines)
        // «VozKey», a pause, «expulsar teclado»: the name only called the command, so it is not typed.
        if commands.contains(where: \.isShortcut), Ayudante.question(in: before) == "" { before = "" }
        finalized = ""
        lastCommand = commands.last
        sound.play()
        onCommand?(commands, before)
    }

    private func teardown() async {
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        inputContinuation?.finish()
        inputContinuation = nil
        analyzer = nil
        resultsTask = nil
        samplesContinuation?.finish()
        samplesContinuation = nil
        samplesTask = nil
        if !CallKeepAlive.holdsSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        phase = .idle
        levels = []
    }

    enum DictationError: LocalizedError {
        case noMicrophone, unsupportedLocale, noAudioFormat
        case modelMissing(SpeechModel)
        var errorDescription: String? {
            switch self {
            case .noMicrophone: String(localized: "Sin permiso de micrófono")
            case .unsupportedLocale: String(localized: "Este iPhone no tiene dictado local en este idioma")
            case .noAudioFormat: String(localized: "No se pudo convertir el audio del micrófono")
            case .modelMissing(let model): String(localized: "Descarga \(model.name) en Ajustes > Modelo de voz")
            }
        }
    }

    // nonisolated so the tap closure is not MainActor-isolated: AVAudio calls it on its own realtime queue.
    nonisolated private static func installTap(on input: AVAudioInputNode, converter: AnalyzerInputConverter,
                                               continuation: AsyncStream<AnalyzerInput>.Continuation,
                                               level: @escaping @Sendable (Float) -> Void) throws {
        try input.tap(bufferSize: 4096) { buffer, time in
            level(loudness(buffer))
            if let converted = try? converter.convert(buffer, at: time) {
                converted.forEach { continuation.yield($0) }
            }
        }
    }

    nonisolated private static func installTap(on input: AVAudioInputNode, converter: SampleConverter,
                                               continuation: AsyncStream<[Float]>.Continuation,
                                               level: @escaping @Sendable (Float) -> Void) throws {
        try input.tap(bufferSize: 4096) { buffer, _ in
            level(loudness(buffer))
            continuation.yield(converter.convert(buffer))
        }
    }

    /// RMS of the first channel on a decibel scale: -60 dB or less is 0, -10 dB or more is 1.
    nonisolated static func loudness(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        let samples = UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))
        let rms = (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
        let db = 20 * log10(max(rms, 1e-7))
        return min(max((db + 60) / 50, 0), 1)
    }
}

private extension AVAudioInputNode {
    /// The iOS 27 tap call, which reports a bad format as an error instead of crashing.
    nonisolated func tap(bufferSize: AVAudioFrameCount, block: @escaping AVAudioNodeTapBlock) throws {
        try __installTap(onBus: 0, bufferSize: bufferSize, format: outputFormat(forBus: 0), error: (), block: block)
    }
}
