import AVFoundation

/// The short «tic» that says a spoken command ran. It plays through the dictation's own engine,
/// so it sounds with the mic on and the ringer off, and is shorter than any phrase the
/// segmenter keeps, so the mic never takes it for speech.
@MainActor
final class CommandSound {
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
    private lazy var tic: AVAudioPCMBuffer? = format.flatMap { Self.tone($0) }

    /// Joins `engine` before it starts. Without the sound the dictation still works, so a failure only leaves it out.
    func attach(to engine: AVAudioEngine) {
        guard player.engine == nil, let format else { return }
        engine.attach(player)
        do {
            try engine.connectNode(player, to: engine.mainMixerNode, format: format)
        } catch {
            engine.detach(player)
        }
    }

    func play() {
        guard let tic, player.engine?.isRunning == true else { return }
        player.scheduleBuffer(tic, at: nil, options: .interrupts)
        if !player.isPlaying { try? player.playAudio() }
    }

    /// 70 ms at 1.4 kHz, with a quick attack and a falling tail so it does not click.
    nonisolated private static func tone(_ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let count = AVAudioFrameCount(format.sampleRate * 0.07)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count), let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = count
        for i in 0..<Int(count) {
            let t = Double(i) / format.sampleRate
            let envelope = min(1, t / 0.004) * exp(-t / 0.018)
            data[i] = Float(0.3 * envelope * sin(2 * .pi * 1_400 * t))
        }
        return buffer
    }
}
