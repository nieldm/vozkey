#if DEBUG
import AVFoundation
import Network
import os
import Synchronization
import UIKit

/// Debug builds launched with `-VozKeyKittenBench` (`scripts/kitten-bench.sh`) measure Kitten against its targets
/// and the system voice, write `Documents/kitten-bench.json` and then do nothing more. The model is downloaded
/// first if it is not on the phone. Times are uptime, in ms.
enum KittenBench {
    static let requested = ProcessInfo.processInfo.arguments.contains("-VozKeyKittenBench")
    static let resultFile = URL.documentsDirectory.appending(path: "kitten-bench.json")
    /// Short and medium answers, for the time to first audio.
    static let sentences = ["hora-1405", "aviso-asi-sueno", "aviso-nada-repetir", "aviso-alvaro-espera", "aviso-ruben-cerro",
                            "agente-saludo", "agente-commit", "agente-pull-request", "ayudante-no-entendi", "pregunta-hora"]
    static let rounds = 3
    private static let logger = Logger(subsystem: "com.nieldm.vozkey", category: "KittenBench")

    static func run() async {
        UIApplication.shared.isIdleTimerDisabled = true
        try? FileManager.default.removeItem(at: resultFile)
        do {
            let report = try await measure()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(report).write(to: resultFile)
            logger.notice("\(report.summary, privacy: .public)")
        } catch {
            let failure = ["runID": runID, "error": error.localizedDescription]
            try? JSONEncoder().encode(failure).write(to: resultFile)
            logger.error("Kitten bench falló: \(error.localizedDescription, privacy: .public)")
        }
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private static var runID: String { UserDefaults.standard.string(forKey: "VozKeyKittenBenchRun") ?? "" }

    private static func measure() async throws -> KittenBenchReport {
        let started = Date()
        let thermalStart = ProcessInfo.processInfo.thermalState
        logger.notice("bench: modelo")
        let download = try await ensureModel()
        logger.notice("bench: modelo listo")
        guard let folder = Libraries.kitten.folder(for: .nano) else { throw KittenError(message: "El modelo no está descargado") }
        let voice = VoiceSettings.shared.kittenVoice
        let speaker = KittenSpeaker(folder: { folder })
        let probe = Probe()
        KittenPlayback.onScheduled = { probe.add(.init(frames: $0, ready: $1, scheduled: $2)) }
        defer { KittenPlayback.onScheduled = nil }

        await KittenModels.shared.unload()
        let beforeLoad = Memory.footprint()
        // Memory while answers are said as the app says them, a sentence at a time; the whole texts of `rtf` after it.
        let speaking = Memory.Peak()
        let cold = try await firstAudio(of: KittenBenchCorpus.text("aviso-mateo-termino"), speaker: speaker, voice: voice, probe: probe)
        let afterLoad = Memory.footprint()
        logger.notice("bench: primer audio frío \(cold, privacy: .public) ms")
        await KittenModels.shared.unload()
        await KittenModels.shared.preload(folder: folder)
        let preloaded = try await firstAudio(of: KittenBenchCorpus.text("aviso-mateo-termino"), speaker: speaker, voice: voice, probe: probe)
        logger.notice("bench: primer audio precargado \(preloaded, privacy: .public) ms")

        var warm: [Double] = []
        for _ in 0..<rounds {
            for id in sentences {
                warm.append(try await firstAudio(of: KittenBenchCorpus.text(id), speaker: speaker, voice: voice, probe: probe))
            }
        }

        logger.notice("bench: huecos")
        let gaps = try await allGaps(speaker: speaker, voice: voice, probe: probe)
        let peakSpeaking = await speaking.stop()

        logger.notice("bench: RTF")
        let rtf = try await realTimeFactors(voice: voice, folder: folder)
        let peakDuringCorpus = max(rtf.cases.map(\.peakMB).max() ?? 0, afterLoad)
        let synthesisOfSentences = sentences.compactMap { id in rtf.cases.first { $0.id == id }?.synthesisMs }

        await KittenModels.shared.unload()
        try await Task.sleep(for: .milliseconds(500))
        let afterRelease = Memory.footprint()
        let threadsBefore = Memory.threads()
        let loadStart = DispatchTime.now().uptimeNanoseconds
        let loaded = try KittenSynthesizer(folder: folder)
        let loadMs = Double(DispatchTime.now().uptimeNanoseconds - loadStart) / 1e6
        let threadsAdded = Memory.threads() - threadsBefore
        withExtendedLifetime(loaded) {}
        logger.notice("bench: voz del sistema")
        let system = await systemVoice()

        return KittenBenchReport(
            runID: runID, startedAt: started, finishedAt: Date(),
            device: await Device.report(thermalStart: thermalStart, threadsAdded: threadsAdded),
            model: .init(name: KittenVoiceModel.nano.rawValue, revision: KittenVoiceModel.revision, voice: voice.rawValue,
                         downloadedThisRun: download != nil, downloadSeconds: download ?? 0),
            firstAudio: .init(coldMs: cold, preloadedMs: preloaded, loadMs: loadMs, warm: .init(warm), warmRuns: warm.count,
                              synthesisOfSentences: .init(synthesisOfSentences)),
            rtf: rtf,
            gaps: gaps,
            memory: .init(beforeLoadMB: beforeLoad, afterLoadMB: afterLoad, peakSpeakingMB: peakSpeaking,
                          peakDuringCorpusMB: peakDuringCorpus, afterReleaseMB: afterRelease, lifetimePeakMB: Memory.lifetimePeak(),
                          extraMB: peakSpeaking - beforeLoad),
            systemVoice: system)
    }

    /// Two answers of the corpus and four of its sentences said one after the other.
    private static func allGaps(speaker: KittenSpeaker, voice: KittenVoice, probe: Probe) async throws -> KittenBenchReport.Gaps {
        var texts: [KittenBenchReport.Gaps.Text] = []
        for id in ["largo-resumen", "aviso-en-maquina"] {
            texts.append(try await gaps(id: id, speaker: speaker, voice: voice, probe: probe))
        }
        let composite = ["agente-saludo", "agente-build-falla", "agente-claude", "ayudante-no-entendi"]
        texts.append(try await gaps(id: composite.joined(separator: "+"), text: composite.map(KittenBenchCorpus.text).joined(separator: " "),
                                    speaker: speaker, voice: voice, probe: probe))
        return .init(texts: texts, count: texts.map(\.count).reduce(0, +), worstMs: texts.map(\.worstMs).max() ?? 0)
    }

    /// Seconds the download took, or nil when the model was already on the phone.
    private static func ensureModel() async throws -> Double? {
        let library = Libraries.kitten
        guard library.state(of: .nano) != .ready else { return nil }
        let start = ContinuousClock.now
        library.download(.nano)
        _ = try await waitUntil(deadline: .now + .seconds(600)) {
            switch library.state(of: .nano) {
            case .ready: return true
            case let .failed(message): throw KittenError(message: message)
            default: return false
            }
        }
        guard library.state(of: .nano) == .ready else { throw KittenError(message: "La descarga no terminó en 10 min") }
        return (ContinuousClock.now - start) / .seconds(1)
    }

    /// From `say` to the first buffer on the player; then it stops, as the rest is not timed.
    private static func firstAudio(of text: String, speaker: KittenSpeaker, voice: KittenVoice, probe: Probe) async throws -> Double {
        logger.notice("bench: dice «\(text.prefix(30), privacy: .public)»")
        probe.reset()
        let start = DispatchTime.now().uptimeNanoseconds
        let saying = Task {
            defer { probe.finish() }
            try await speaker.say(text, voice: voice, speed: 1)
        }
        let first = await probe.first()
        logger.notice("bench: primer búfer \(first != nil, privacy: .public)")
        speaker.stop()
        try await saying.value
        logger.notice("bench: say terminó")
        guard let first else { throw KittenError(message: "Kitten no dijo «\(text)»") }
        return Double(first.scheduled - start) / 1e6
    }

    /// Each case synthesized `rounds` times, with no playback: synthesis time over the audio's length.
    private static func realTimeFactors(voice: KittenVoice, folder: URL) async throws -> KittenBenchReport.RTF {
        let tokenizer = try KittenTokenizer(vocabURL: folder.appending(path: KittenSynthesizer.vocabFile))
        var cases: [KittenBenchReport.RTF.Case] = []
        for (id, text) in KittenBenchCorpus.cases {
            var times: [Double] = []
            var seconds = 0.0
            let peak = Memory.Peak()
            for _ in 0..<rounds {
                let start = DispatchTime.now().uptimeNanoseconds
                let samples = try await KittenModels.shared.samples(of: text, voice: voice, speed: 1, keepStart: true, folder: folder)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
                seconds = Double(samples.count) / Double(KittenSynthesizer.sampleRate)
            }
            let peakMB = await peak.stop()
            logger.notice("bench: RTF \(id, privacy: .public) \(times, privacy: .public) ms, \(seconds, privacy: .public) s")
            let frontStart = DispatchTime.now().uptimeNanoseconds
            _ = tokenizer.chunks(text)
            let frontEnd = Double(DispatchTime.now().uptimeNanoseconds - frontStart) / 1e6
            let synthesis = KittenBenchStats(times).median
            cases.append(.init(id: id, audioSeconds: seconds, synthesisMs: synthesis, synthesisMsRange: [times.min() ?? 0, times.max() ?? 0],
                               frontEndMs: frontEnd, rtf: synthesis / 1000 / seconds, peakMB: peakMB))
        }
        return .init(rounds: rounds, cases: cases, stats: .init(cases.map(\.rtf)))
    }

    /// Says `text` to the end and finds where the player ran out before the next piece was ready. Each piece after
    /// the first starts with kittenml's 0.15 s of silence, which is part of its audio, not a gap.
    private static func gaps(id: String, text: String? = nil, speaker: KittenSpeaker, voice: KittenVoice,
                             probe: Probe) async throws -> KittenBenchReport.Gaps.Text {
        probe.reset()
        let text = text ?? KittenBenchCorpus.text(id)
        try await speaker.say(text, voice: voice, speed: 1)
        let events = probe.events
        guard let first = events.first else { throw KittenError(message: "Kitten no dijo «\(id)»") }
        let rate = Double(KittenSynthesizer.sampleRate)
        var end = Double(first.scheduled) / 1e6 + Double(first.frames) / rate * 1000
        var slack: [Double] = []
        for event in events.dropFirst() {
            slack.append(end - Double(event.ready) / 1e6)
            end = max(end, Double(event.scheduled) / 1e6) + Double(event.frames) / rate * 1000
        }
        let late = slack.filter { $0 < 0 }
        return .init(id: id, pieces: events.count, expectedPieces: KittenSpeaker.pieces(of: text).count, count: late.count,
                     worstMs: late.min().map { -$0 } ?? 0, minSlackMs: slack.min() ?? 0)
    }

    /// The system voice through `SystemSpeaker`: from `speak` to `didStart`, the first utterance apart.
    private static func systemVoice() async -> KittenBenchReport.SystemVoice {
        let speaker = SystemSpeaker()
        let started = OSAllocatedUnfairLock<(UInt64, String?)?>(initialState: nil)
        SystemSpeaker.onStart = { uptime, voice in started.withLock { $0 = $0 ?? (uptime, voice) } }
        defer { SystemSpeaker.onStart = nil }
        var voice: String?
        func time(_ id: String) async -> Double? {
            started.withLock { $0 = nil }
            let start = DispatchTime.now().uptimeNanoseconds
            await speaker.speakToEnd(KittenBenchCorpus.text(id), rate: 1, voice: nil)
            guard let (uptime, identifier) = started.withLock({ $0 }) else { return nil }
            voice = identifier
            return Double(uptime - start) / 1e6
        }
        var times: [Double] = []
        for id in [sentences[0]] + Array(repeating: sentences, count: rounds).joined() {
            if let ms = await time(id) { times.append(ms) }
        }
        logger.notice("bench: sistema seguidas \(times, privacy: .public)")
        var spaced: [Double] = []
        for id in sentences {
            try? await Task.sleep(for: .milliseconds(1500))
            if let ms = await time(id) { spaced.append(ms) }
        }
        logger.notice("bench: sistema con pausa \(spaced, privacy: .public)")
        return .init(voice: voice ?? "", coldMs: times.first ?? 0, warm: .init(Array(times.dropFirst())), warmRuns: max(0, times.count - 1),
                     spaced: .init(spaced))
    }

    /// The buffers `KittenPlayback` scheduled since `reset`.
    nonisolated final class Probe: Sendable {
        struct Event: Sendable {
            let frames: Int
            let ready: UInt64
            let scheduled: UInt64
        }

        private let state = Mutex<(events: [Event], waiter: CheckedContinuation<Event?, Never>?)>(([], nil))

        var events: [Event] { state.withLock(\.events) }

        func reset() { state.withLock { $0.events = [] } }

        func add(_ event: Event) {
            let waiter = state.withLock { state in
                state.events.append(event)
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.resume(returning: event)
        }

        /// The first buffer, or nil when `say` ended with none.
        func first() async -> Event? {
            await withCheckedContinuation { continuation in
                let first = state.withLock { state in
                    if state.events.isEmpty { state.waiter = continuation }
                    return state.events.first
                }
                if let first { continuation.resume(returning: first) }
            }
        }

        /// `say` returned: whoever still waits for a first buffer gets none.
        func finish() {
            let waiter = state.withLock { state in
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.resume(returning: nil)
        }
    }
}

/// What the device is and how it is.
nonisolated private enum Device {
    @MainActor static func report(thermalStart: ProcessInfo.ThermalState, threadsAdded: Int) async -> KittenBenchReport.Device {
        let session = AVAudioSession.sharedInstance()
        let info = ProcessInfo.processInfo
        return .init(model: model, systemVersion: UIDevice.current.systemVersion, simulator: simulator,
                     processorCount: info.activeProcessorCount, thermalStart: name(thermalStart), thermalEnd: name(info.thermalState),
                     lowPowerMode: info.isLowPowerModeEnabled, build: "Debug", ortIntraOpThreads: "0 (default of ONNX Runtime)",
                     threadsAddedByLoad: threadsAdded, network: await network(), outputLatencyMs: session.outputLatency * 1000,
                     ioBufferMs: session.ioBufferDuration * 1000, muted: SpokenAudio.muted)
    }

    static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static var simulator: Bool { ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] != nil }

    static func name(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    /// Whether a network path was there while it ran: «satisfied» means it was not offline.
    static func network() async -> String {
        let monitor = NWPathMonitor()
        defer { monitor.cancel() }
        return await withCheckedContinuation { continuation in
            let once = OSAllocatedUnfairLock(initialState: false)
            monitor.pathUpdateHandler = { path in
                guard !once.withLock({ defer { $0 = true }; return $0 }) else { return }
                continuation.resume(returning: "\(path.status)")
            }
            monitor.start(queue: .global())
        }
    }
}

/// The app's memory as iOS counts it against its limit (`phys_footprint`), in MB, and its threads.
nonisolated private enum Memory {
    static func footprint() -> Double { Double(info().phys_footprint) / 1_048_576 }

    static func lifetimePeak() -> Double { Double(info().ledger_phys_footprint_peak) / 1_048_576 }

    private static func info() -> task_vm_info_data_t {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return info
    }

    static func threads() -> Int {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return 0 }
        for index in 0..<Int(count) { mach_port_deallocate(mach_task_self_, list[index]) }
        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: list), vm_size_t(Int(count) * MemoryLayout<thread_t>.stride))
        return Int(count)
    }

    /// The highest footprint while it runs, sampled every 10 ms.
    final class Peak: Sendable {
        private let task: Task<Double, Never>

        init() {
            task = Task.detached {
                var peak = Memory.footprint()
                while !Task.isCancelled {
                    peak = max(peak, Memory.footprint())
                    try? await Task.sleep(for: .milliseconds(10))
                }
                return max(peak, Memory.footprint())
            }
        }

        func stop() async -> Double {
            task.cancel()
            return await task.value
        }
    }
}
#endif
