import AVFoundation
import Foundation
import Observation
import SwiftUI
import UIKit

/// Push-to-talk prototype: turns `status` notifications into dictation start/stop,
/// and logs what happened so a background or locked run can be read afterwards.
enum PTTTrigger {
    enum Mode: String, CaseIterable, Identifiable {
        case off
        /// No firmware change: any change of the connected mask toggles dictation.
        /// Test by turning a target's Bluetooth off and on.
        case connectionChange
        /// Proposed protocol: `status` byte 4 bit 4 held = listening.
        case pttBit
        var id: String { rawValue }
    }

    enum Action: Equatable { case none, start, stop, toggle }

    static let pttFlag: UInt8 = 0x10

    /// `old` and `new` are raw 8-byte `status` values; `old` is nil on the first read.
    static func action(mode: Mode, old: Data?, new: Data) -> Action {
        guard let old, old.count == 8, new.count == 8 else { return .none }
        switch mode {
        case .off: return .none
        case .connectionChange: return old[2] != new[2] ? .toggle : .none
        case .pttBit:
            let was = old[4] & pttFlag != 0, now = new[4] & pttFlag != 0
            if !was && now { return .start }
            if was && !now { return .stop }
            return .none
        }
    }
}

@Observable
final class PushToTalk {
    static let shared = PushToTalk()

    var mode: PTTTrigger.Mode = PTTTrigger.Mode(rawValue: UserDefaults.standard.string(forKey: "pttMode") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "pttMode") }
    }
    /// Keeps a second engine recording (and throwing samples away) so the audio
    /// session stays active in background; tests whether a warm session allows start.
    var keepWarm = false {
        didSet { keepWarm ? warmUp() : coolDown() }
    }
    private(set) var log: [String] = UserDefaults.standard.stringArray(forKey: "pttLog") ?? []

    private var lastRaw: Data?
    private let warmEngine = AVAudioEngine()

    func record(_ line: String) {
        let app = UIApplication.shared
        let state = switch app.applicationState {
        case .active: "fg"
        case .inactive: "inactive"
        case .background: "bg"
        @unknown default: "?"
        }
        let entry = "\(Date().formatted(date: .omitted, time: .standard)) [\(state)\(app.isProtectedDataAvailable ? "" : ",locked")] \(line)"
        log.insert(entry, at: 0)
        log = Array(log.prefix(200))
        UserDefaults.standard.set(log, forKey: "pttLog")
        NSLog("VozKeyPTT %@", entry)
    }

    func clearLog() {
        log = []
        UserDefaults.standard.removeObject(forKey: "pttLog")
    }

    /// Called for every `status` notification.
    func statusChanged(_ raw: Data) -> PTTTrigger.Action {
        defer { lastRaw = raw }
        let action = PTTTrigger.action(mode: mode, old: lastRaw, new: raw)
        if action != .none { record("trigger \(action) status=\(raw.map { String(format: "%02x", $0) }.joined())") }
        return action
    }

    private func warmUp() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let input = warmEngine.inputNode
            input.installTap(onBus: 0, bufferSize: 4096, format: input.outputFormat(forBus: 0)) { _, _ in }
            warmEngine.prepare()
            try warmEngine.start()
            record("warm engine on")
        } catch {
            record("warm engine failed: \(Self.describe(error))")
        }
    }

    private func coolDown() {
        guard warmEngine.isRunning else { return }
        warmEngine.inputNode.removeTap(onBus: 0)
        warmEngine.stop()
        record("warm engine off")
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        return "\(ns.domain) \(ns.code) \(ns.localizedDescription)"
    }
}

struct PushToTalkView: View {
    @Bindable var ptt = PushToTalk.shared

    var body: some View {
        List {
            Section("Disparador (prototipo)") {
                Picker("Modo", selection: $ptt.mode) {
                    Text("Apagado").tag(PTTTrigger.Mode.off)
                    Text("Cambio de conexión").tag(PTTTrigger.Mode.connectionChange)
                    Text("Bit PTT (firmware nuevo)").tag(PTTTrigger.Mode.pttBit)
                }
                Toggle("Mantener micrófono activo", isOn: $ptt.keepWarm)
            }
            Section {
                ForEach(Array(ptt.log.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced())
                }
            } header: {
                HStack {
                    Text("Registro")
                    Spacer()
                    Button("Borrar") { ptt.clearLog() }
                }
            }
        }
        .navigationTitle("Push-to-talk")
    }
}
