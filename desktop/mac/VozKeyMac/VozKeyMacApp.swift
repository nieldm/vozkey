import ApplicationServices
import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// Menu bar app: a global shortcut for push to talk, and the app in focus sent to the board
/// so the iPhone can adapt (chat mode, app-only shortcuts).
@main
struct VozKeyMacApp: App {
    @State private var model = Model()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(systemName: model.talking ? "mic.fill" : "mic")
        }
        .menuBarExtraStyle(.window)
    }
}

@Observable
final class Model {
    enum Mode: String, CaseIterable { case hold, toggle }

    let link = HostLink()
    let usb = USBWatch()
    private(set) var talking = false
    private(set) var focus = ""
    /// The last panel action and its error, if any, for the menu.
    private(set) var lastAction: String?
    private var hotkey: Hotkey?
    private var modifierMonitor: ModifierMonitor?
    private let recorder = ShortcutRecorder()

    private(set) var shortcut: PTTShortcut {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: "hotkey") }
    }
    /// True while the panel waits for the keys of a new shortcut.
    private(set) var recording = false
    /// Why the last recorded shortcut was not taken.
    private(set) var shortcutError: String?
    /// Accessibility permission, which a Modificador solo needs; checked again every few seconds.
    private(set) var trusted = AXIsProcessTrusted()
    var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
    }
    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set { try? newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
    }

    init() {
        let saved = UserDefaults.standard.data(forKey: "hotkey").flatMap { try? JSONDecoder().decode(PTTShortcut.self, from: $0) }
        shortcut = saved ?? .standard
        mode = Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .hold
        hotkey = Hotkey { [weak self] down in self?.key(down) }
        modifierMonitor = ModifierMonitor(mode: { [weak self] in self?.mode == .toggle ? .toggle : .hold }) { [weak self] out in
            self?.key(out != .stop)
        }
        _ = activate(shortcut)
        link.onAction = { [weak self] action in
            let error = HostActions.run(action)
            self?.lastAction = error ?? "\(action.kind) \(action.argument)"
            self?.sendApps(force: action.kind == .refresh)
        }
        link.onReady = { [weak self] in self?.sendApps(force: true) }
        // Window titles and window switching need Accessibility; ask once at launch.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sendApps() }
            }
        }
        // Window titles change without a notification: look every few seconds, send on change.
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sendApps()
                self?.checkTrust()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.updateFocus() } }
        updateFocus()
    }

    func key(_ down: Bool) {
        switch PTTMode.next(mode: mode == .hold ? .hold : .toggle, talking: talking, keyDown: down) {
        case .some(let on): setTalking(on)
        case .none: break
        }
    }

    func startRecording() {
        hotkey?.unregister()
        modifierMonitor?.stop()
        recording = true
        shortcutError = nil
        // The recorder sees keys only while VozKey is in front.
        NSApp.activate()
        recorder.start { [weak self] outcome in self?.finishRecording(outcome) }
    }

    func resetShortcut() {
        recorder.stop()
        finishRecording(.recorded(.standard))
    }

    private func finishRecording(_ outcome: ShortcutRecording.Outcome) {
        recording = false
        switch outcome {
        case .recorded(let new) where activate(new):
            shortcut = new
        case .recorded:
            shortcutError = "Ese atajo ya lo usa otra app"
            _ = activate(shortcut)
        case .rejected(let rejection):
            shortcutError = rejection.message
            _ = activate(shortcut)
        case .cancelled:
            _ = activate(shortcut)
        }
    }

    /// Listens for the shortcut; false when the system refused its hot key.
    private func activate(_ shortcut: PTTShortcut) -> Bool {
        switch shortcut {
        case .keyCombo(let keyCode, let modifiers):
            modifierMonitor?.stop()
            return hotkey?.register(keyCode: keyCode, modifiers: modifiers) ?? false
        case .modifier(let keyCode):
            hotkey?.unregister()
            modifierMonitor?.start(keyCode)
            return true
        }
    }

    /// When the permission arrives, restart the monitor so it sees other apps' keys.
    private func checkTrust() {
        let now = AXIsProcessTrusted()
        guard now != trusted else { return }
        trusted = now
        if now, !recording, case .modifier = shortcut { _ = activate(shortcut) }
    }

    func setTalking(_ on: Bool) {
        talking = on
        link.setPTT(on)
    }

    private var sentApps: ClientState?

    /// Sends the open apps and windows when they changed (or always, when forced).
    func sendApps(force: Bool = false) {
        let state = OpenApps.snapshot()
        guard force || state != sentApps, link.state == .ready,
              let json = try? JSONEncoder().encode(state) else { return }
        sentApps = state
        link.send(message: json)
    }

    private func updateFocus() {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? app?.bundleIdentifier ?? ""
        guard name != focus else { return }
        focus = name
        link.setFocus(name)
        sendApps()
    }
}

/// Hold: talk while the key is down. Toggle: each press starts or stops.
enum PTTMode {
    enum Kind { case hold, toggle }

    /// The new talking state, or nil when nothing changes.
    static func next(mode: Kind, talking: Bool, keyDown: Bool) -> Bool? {
        switch mode {
        case .hold: keyDown == talking ? nil : keyDown
        case .toggle: keyDown ? !talking : nil
        }
    }
}

struct MenuContent: View {
    @Bindable var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(stateText, systemImage: model.link.state == .ready ? "keyboard.fill" : "keyboard")
                .foregroundStyle(model.link.state == .ready ? .green : .secondary)
            if model.usb.connected {
                Label("Conectado por USB", systemImage: "cable.connector")
                    .foregroundStyle(.green)
            }
            if let error = model.link.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            LabeledContent("En foco", value: model.focus.isEmpty ? "—" : model.focus)
            if let action = model.lastAction {
                LabeledContent("Última acción", value: action).font(.caption)
            }
            Divider()
            LabeledContent("Atajo") {
                HStack {
                    Button(model.recording ? "Pulsa el atajo…" : model.shortcut.label) { model.startRecording() }
                        .disabled(model.recording)
                    Button("Restablecer") { model.resetShortcut() }
                        .disabled(model.shortcut == .standard && !model.recording)
                }
            }
            if let error = model.shortcutError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            if case .modifier = model.shortcut, !model.trusted {
                Text("\(model.shortcut.label) necesita el permiso de Accesibilidad")
                    .font(.caption).foregroundStyle(.orange)
                Button("Abrir Accesibilidad") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
            }
            Picker("Modo", selection: $model.mode) {
                Text("Mantener pulsado").tag(Model.Mode.hold)
                Text("Pulsar para empezar y parar").tag(Model.Mode.toggle)
            }
            .pickerStyle(.radioGroup)
            Button(model.talking ? "Parar" : "Hablar") { model.setTalking(!model.talking) }
                .disabled(model.link.state != .ready)
            Toggle("Abrir al iniciar sesión", isOn: $model.launchAtLogin)
            Divider()
            Text("El iPhone tiene que tener VozKey abierta y delante.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Salir") { NSApp.terminate(nil) }
        }
        .padding()
        .frame(width: 300)
    }

    private var stateText: String {
        switch model.link.state {
        case .bluetoothOff: "Bluetooth apagado"
        case .searching: "Buscando VozKey…"
        case .connecting: "Conectando…"
        case .ready: model.talking ? "Escuchando…" : "Conectado por Bluetooth"
        }
    }
}
