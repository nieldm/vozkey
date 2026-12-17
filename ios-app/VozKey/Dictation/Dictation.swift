import AVFoundation
import Foundation
import Observation
import Speech

/// On-device dictation with SpeechAnalyzer. Text never leaves the phone except to the board.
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

    var locale = Locale(identifier: "es-ES")

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?

    var transcript: String { finalized + volatile }

    /// Called when a finalized segment ends in a spoken command, with the text heard before it.
    /// That text is removed from the transcript; listening continues.
    var onCommand: (([VoiceCommand], String) -> Void)?

    func start() async {
        guard phase == .idle else { return }
        phase = .preparing
        finalized = ""
        volatile = ""
        lastError = nil
        do {
            guard await AVAudioApplication.requestRecordPermission() else {
                throw DictationError.noMicrophone
            }
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
            if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await install.downloadAndInstall()
            }
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw DictationError.unsupportedLocale
            }

            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let (inputs, continuation) = AsyncStream<AnalyzerInput>.makeStream()
            inputContinuation = continuation
            let converter = AnalyzerInputConverter(analyzerFormat: format)
            let input = engine.inputNode
            Self.installTap(on: input, converter: converter, continuation: continuation)

            let analyzer = SpeechAnalyzer(modules: [transcriber])
            self.analyzer = analyzer
            resultsTask = Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        let text = String(result.text.characters)
                        if result.isFinal {
                            self?.finalized += text
                            self?.volatile = ""
                            self?.handleCommand()
                        } else {
                            self?.volatile = text
                        }
                    }
                } catch {
                    self?.lastError = error.localizedDescription
                }
            }

            engine.prepare()
            try engine.start()
            try await analyzer.start(inputSequence: inputs)
            phase = .listening
        } catch {
            lastError = error.localizedDescription
            await teardown()
        }
    }

    /// Stops listening and returns the full transcript once every result is final.
    func stop() async -> String {
        guard phase == .listening else { return transcript }
        phase = .finishing
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        inputContinuation?.finish()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            lastError = error.localizedDescription
        }
        await resultsTask?.value
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        await teardown()
        return text
    }

    private func handleCommand() {
        guard let (commands, before, _) = VoiceCommand.parseChain(finalized) else { return }
        finalized = ""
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
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        phase = .idle
    }

    enum DictationError: LocalizedError {
        case noMicrophone, unsupportedLocale
        var errorDescription: String? {
            switch self {
            case .noMicrophone: "Sin permiso de micrófono"
            case .unsupportedLocale: "Este iPhone no tiene dictado local en este idioma"
            }
        }
    }

    // nonisolated so the tap closure is not MainActor-isolated: AVAudio calls it on its own realtime queue.
    nonisolated private static func installTap(on input: AVAudioInputNode, converter: AnalyzerInputConverter,
                                               continuation: AsyncStream<AnalyzerInput>.Continuation) {
        input.installTap(onBus: 0, bufferSize: 4096, format: input.outputFormat(forBus: 0)) { buffer, time in
            if let converted = try? converter.convert(buffer, at: time) {
                converted.forEach { continuation.yield($0) }
            }
        }
    }
}
