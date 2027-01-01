import AVFoundation
import UIKit

/// While a Llamada is on and the app is in the background, an engine of its own plays silence. With the
/// mic off between turns iOS would suspend VozKey; this way the Agentes' events, answers and notices
/// keep arriving with the phone locked. Dictation and the speaker leave the session active meanwhile
/// (`holdsSession`): deactivating it would stop this engine too.
@MainActor
final class CallKeepAlive {
    static let shared = CallKeepAlive()

    /// Read on the speaker's queue too; only written on the main actor.
    nonisolated(unsafe) private(set) static var holdsSession = false

    /// Whether a Llamada is on; a test or a preview may give its own.
    var callOn: () -> Bool = { PluginRegistry.shared.activeCall != nil }

    private let engine = AVAudioEngine()
    private var observers: [NSObjectProtocol] = []
    private var watch: Task<Void, Never>?

    /// Off the main actor: the render block runs on the audio thread.
    nonisolated private static func silence(_ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { silent, _, _, buffers in
            for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            silent.pointee = true
            return noErr
        }
    }

    func install() {
        guard observers.isEmpty else { return }
        let format = engine.mainMixerNode.outputFormat(forBus: 0)
        let silence = Self.silence(format)
        engine.attach(silence)
        // Should it fail, the engine does not start and the Llamada goes on as before, without keeping awake.
        try? engine.connectNode(silence, to: engine.mainMixerNode, format: format)
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIApplication.didEnterBackgroundNotification, UIApplication.didBecomeActiveNotification,
            .AVAudioEngineConfigurationChange, AVAudioSession.resumptionRecommendationNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
    }

    /// Starts or stops the engine as the app's state and the Llamada say. Changing the session's category
    /// (the speaker, dictation) stops the engine; the configuration change brings it back here.
    func update() {
        if UIApplication.shared.applicationState == .background, callOn() { start() } else { stop() }
    }

    private func start() {
        Self.holdsSession = true
        if !engine.isRunning {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playAndRecord && session.category != .playback {
                try? session.setCategory(.playAndRecord, mode: .measurement, options: .defaultToSpeaker)
            }
            try? session.setActive(true)
            try? engine.start()
        }
        // The Llamada may end in the background, by hc or a hang-up: then the engine stops too.
        guard watch == nil else { return }
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                self?.update()
            }
        }
    }

    private func stop() {
        watch?.cancel()
        watch = nil
        guard Self.holdsSession else { return }
        Self.holdsSession = false
        engine.stop()
        if UIApplication.shared.applicationState == .background {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
