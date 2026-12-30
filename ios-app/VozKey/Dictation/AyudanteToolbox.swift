import Foundation

/// The Herramientas the app itself exposes to the Ayudante. Everything goes to one named computer and the
/// active one stays as it was, except when the user asks to change it.
struct AyudanteToolbox {
    /// What the tools see of the board, so tests need none.
    struct Computers {
        var targets: () -> [VozKeyProtocol.Target]
        var active: () -> UInt8?
        /// The app in front on a target, when its client says it.
        var focus: (UInt8) -> String?
        /// Asks a target's client for its open apps; nil when it does not answer.
        var apps: (UInt8) async throws -> [ClientState.App]?
    }

    let computers: Computers
    let runner: CommandRunner
    let link: any BoardSender
    let catalog: AyudanteCatalog
    let plugins: PluginRegistry
    /// How long an app may take to come to the front.
    var patience: Duration = .seconds(4)

    static let maxText = 2_000

    /// Text the model wrote is on a computer: Enter could now send or run it.
    private final class Typed { var text = false }

    func tools() -> [AppTool] {
        let typed = Typed()
        return [listComputers, listApps, switchComputer, typeText(typed), pressKeys(typed), openApp, openURL, mediaKey, runShortcut]
            + [runCommand(typed)].compactMap { $0 }
            + plugins.activePlugins.flatMap { ($0 as? any OffersTools)?.tools() ?? [] }
    }

    // MARK: Computers

    private static let computer = AppTool.Parameter(name: "computer", description: "Name of the computer. Omit it for the active one.",
                                                    required: false)

    private func name(_ target: VozKeyProtocol.Target) -> String {
        if !target.name.isEmpty { return target.name }
        return target.isUSB || target.isNetworkMac ? target.title : String(localized: "hueco \(target.id + 1)")
    }

    /// The connected computer the model named, or the active one.
    private func target(_ arguments: AppTool.Arguments) throws -> VozKeyProtocol.Target {
        guard link.hasBoard else { throw AppToolMistake("the VozKey board is not connected, so nothing can reach a computer. Tell the user to turn it on") }
        let known = computers.targets().filter { $0.paired || $0.isUSB }
        let names = known.filter(\.connected).map(name).joined(separator: ", ")
        let id: UInt8? = if let said = arguments["computer"] { VoiceCommand.resolve(said, in: known) } else { computers.active() }
        guard let id, let target = known.first(where: { $0.id == id }) else {
            throw AppToolMistake("name one computer. Connected: \(names)")
        }
        guard target.connected else { throw AppToolMistake("\(name(target)) is not connected. Connected: \(names)") }
        return target
    }

    /// « en Mac», for the steps.
    private func place(_ arguments: AppTool.Arguments) -> String {
        guard let target = try? target(arguments) else { return "" }
        return String(localized: " en \(name(target))")
    }

    private var listComputers: AppTool {
        AppTool(name: "list_computers", description: "The computers VozKey can control, which are connected, the active one and the app in front.",
                symbol: "desktopcomputer", acts: false, step: { _ in String(localized: "Mirar los ordenadores") }, run: { _ in
            let active = computers.active()
            let lines = computers.targets().filter { $0.paired || $0.isUSB }.map { target in
                [name(target), target.connected ? "connected" : "not connected",
                 active == target.id || (active == VozKeyProtocol.broadcastTarget && target.connected) ? "active" : nil,
                 computers.focus(target.id).map { "app in front: \($0)" }].compactMap { $0 }.joined(separator: ", ")
            }
            return lines.isEmpty ? "None." : lines.joined(separator: "\n")
        })
    }

    private var listApps: AppTool {
        AppTool(name: "list_open_apps", description: "The apps open on a computer, with their windows.", parameters: [Self.computer],
                symbol: "macwindow", acts: false, step: { String(localized: "Ver las apps abiertas") + place($0) }, run: { arguments in
            let target = try target(arguments)
            guard let apps = try await computers.apps(target.id) else {
                throw AppToolMistake("\(name(target)) does not have the VozKey app, so its apps are unknown")
            }
            return apps.map { app in
                app.name + (app.active ? " (in front)" : "") + (app.windows.isEmpty ? "" : ": " + app.windows.prefix(5).joined(separator: " | "))
            }.joined(separator: "\n")
        })
    }

    private var switchComputer: AppTool {
        AppTool(name: "switch_computer", description: "Makes a computer the active one, where the user's dictation goes. Not needed to act on it.",
                parameters: [.init(name: "computer", description: "Name of the computer.")], symbol: "arrow.left.arrow.right",
                step: { String(localized: "Cambiar a \($0["computer"] ?? "")") }, run: { arguments in
            let target = try target(arguments)
            try await runner.inOrder { try await link.send(command: VozKeyProtocol.setTarget(target.id)) }
            return "\(name(target)) is active."
        })
    }

    // MARK: Keyboard

    private func typeText(_ typed: Typed) -> AppTool {
        AppTool(name: "type_text", description: """
            Types text where the cursor is. It does not press Enter. If the text is for one app, give it: nothing is typed unless it is in front.
            """, parameters: [
            .init(name: "text", description: "The exact text."), Self.computer,
            .init(name: "app", description: "The app that must be in front.", required: false),
        ], symbol: "keyboard",
        // A line break, or a chat target, presses Enter after what the model wrote.
        needsConfirmation: { ($0["text"] ?? "").contains(where: \.isNewline) || ((try? target($0))?.chat ?? false) },
        step: { String(localized: "Escribir «\(AppTool.short($0["text"] ?? ""))»") + place($0) }, run: { arguments in
            let target = try target(arguments), text = arguments["text"] ?? ""
            guard text.count <= Self.maxText else { throw AppToolMistake("the text is longer than \(Self.maxText) characters") }
            typed.text = true
            try await runner.act(on: target.id) {
                if let app = arguments["app"], !FocusProfiles.matches(computers.focus(target.id), app) {
                    throw AppToolMistake("\(app) is not in front on \(name(target)): \(computers.focus(target.id) ?? "the app in front is unknown")")
                }
                try await link.send(text: text)
            }
            return "Typed."
        })
    }

    private func pressKeys(_ typed: Typed) -> AppTool {
        AppTool(name: "press_keys", description: """
            Presses keys, in order, up to 8 separated by spaces: "enter", "esc", "tab", "cmd+t", "ctrl+shift+p". Macs use cmd; PCs use ctrl.
            """, parameters: [.init(name: "keys", description: "The keys."), Self.computer], symbol: "command",
        needsConfirmation: { arguments in typed.text && (Self.keys(arguments["keys"] ?? "") ?? []).contains(where: Self.isEnter) },
        step: { arguments in
            let shown = Self.keys(arguments["keys"] ?? "")?.map(\.symbols).joined(separator: " ") ?? arguments["keys"] ?? ""
            return String(localized: "Pulsar \(shown)") + place(arguments)
        }, run: { arguments in
            guard let keys = Self.keys(arguments["keys"] ?? "") else { throw AppToolMistake("unknown keys: \(arguments["keys"] ?? "")") }
            let target = try target(arguments)
            try await runner.inOrder { try await link.send(command: VozKeyProtocol.keyCombo(target: target.id, keys)) }
            return "Pressed."
        })
    }

    /// «cmd+t enter» as the board's combinations; nil when one is no key.
    static func keys(_ text: String) -> [KeyCombo]? {
        let modifiers: [String: UInt8] = [
            "cmd": KeyCombo.gui, "command": KeyCombo.gui, "win": KeyCombo.gui, "super": KeyCombo.gui, "meta": KeyCombo.gui,
            "ctrl": KeyCombo.ctrl, "control": KeyCombo.ctrl, "alt": KeyCombo.alt, "option": KeyCombo.alt, "opt": KeyCombo.alt,
            "shift": KeyCombo.shift,
        ]
        let others = ["return": "Enter", "intro": "Enter", "escape": "Esc", "backspace": "Backspace ⌫", "delete": "Backspace ⌫", "del": "Del ⌦",
                      "right": "→", "left": "←", "down": "↓", "up": "↑", "pageup": "PgUp", "pagedown": "PgDn", "plus": "="]
        let parts = text.lowercased().split { $0.isWhitespace }
        guard (1...8).contains(parts.count) else { return nil }
        var out: [KeyCombo] = []
        for part in parts {
            // «cmd++» and a lone «+» are not split on their own key.
            var names = part.split(separator: "+").map(String.init)
            guard let last = names.popLast() else { return nil }
            var mask: UInt8 = 0
            for name in names {
                guard let modifier = modifiers[name] else { return nil }
                mask |= modifier
            }
            let label = others[last] ?? last
            guard let key = HIDKey.all.first(where: { $0.label.lowercased() == label.lowercased() }) else { return nil }
            out.append(KeyCombo(modifiers: mask, key: key.code))
        }
        return out
    }

    /// Enter, and Ctrl+J and Ctrl+M, which terminals take as Enter.
    static func isEnter(_ combo: KeyCombo) -> Bool {
        combo.key == HIDKey.code("Enter")
            || (combo.modifiers & KeyCombo.ctrl != 0 && [HIDKey.code("J"), HIDKey.code("M")].contains(combo.key))
    }

    // MARK: Desktop client

    private func host(_ kind: HostAction.Kind, _ argument: String = "", on target: VozKeyProtocol.Target) async throws {
        guard argument.utf8.count <= HostAction.maxArgumentBytes else {
            throw AppToolMistake("longer than \(HostAction.maxArgumentBytes) bytes")
        }
        try await PadRunner.host(HostAction(kind: kind, argument: argument), target: target.id, link: link)
    }

    private var openApp: AppTool {
        AppTool(name: "open_app", description: "Opens an app, or brings it to the front if it is open.",
                parameters: [.init(name: "app", description: "Name of the app."), Self.computer], symbol: "app",
                step: { String(localized: "Abrir \($0["app"] ?? "")") + place($0) }, run: { arguments in
            let target = try target(arguments), app = arguments["app"] ?? ""
            try await host(.openApp, app, on: target)
            if try await waitUntil(deadline: .now + patience, { FocusProfiles.matches(computers.focus(target.id), app) }) {
                return "\(app) is in front."
            }
            return "Asked for, but \(app) was not seen in front (now: \(computers.focus(target.id) ?? "unknown"))."
        })
    }

    private var openURL: AppTool {
        AppTool(name: "open_url", description: "Opens a web address in the browser.",
                parameters: [.init(name: "url", description: "http or https address, at most 64 characters."), Self.computer], symbol: "link",
                step: { String(localized: "Abrir \($0["url"] ?? "")") + place($0) }, run: { arguments in
            guard let url = arguments["url"], let scheme = URL(string: url)?.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
                throw AppToolMistake("only http and https addresses")
            }
            try await host(.openURL, url, on: try target(arguments))
            return "Asked for."
        })
    }

    private var mediaKey: AppTool {
        AppTool(name: "media_key", description: "Presses a media or volume key.",
                parameters: [.init(name: "key", description: "The key.",
                                   choices: MediaKey.allCases.filter { $0 != .eject }.map(\.rawValue)), Self.computer],
                symbol: "playpause", step: { (MediaKey(rawValue: $0["key"] ?? "")?.name ?? "") + place($0) }, run: { arguments in
            guard let key = MediaKey(rawValue: arguments["key"] ?? "") else { throw AppToolMistake("unknown key") }
            let target = try target(arguments)
            try await link.send(command: VozKeyProtocol.media(target: target.id, key))
            return "Pressed."
        })
    }

    private var runShortcut: AppTool {
        AppTool(name: "run_on_computer", description: "Runs a macOS Shortcut by its name, or a shell command on Linux.",
                parameters: [.init(name: "command", description: "The Shortcut's name, or the command."), Self.computer], symbol: "terminal",
                needsConfirmation: { _ in true },
                step: { String(localized: "Ejecutar «\($0["command"] ?? "")»") + place($0) }, run: { arguments in
            try await host(.runShortcut, arguments["command"] ?? "", on: try target(arguments))
            return "Asked for. Its result is unknown."
        })
    }

    // MARK: Commands of the user

    /// The user's Atajos and the plugins' commands, under one tool so the list stays short.
    private func runCommand(_ typed: Typed) -> AppTool? {
        let own = Set(plugins.activePlugins.filter { $0 is any OffersTools }.map(\.id))
        let entries = catalog.entries.filter { entry in
            switch entry.command {
            case .shortcut: true
            case .plugin(let id, _, _): !own.contains(id)
            default: false
            }
        }.prefix(AyudanteCatalog.maxEntries)
        guard !entries.isEmpty else { return nil }
        let list = entries.map { "\($0.id): \($0.title)\($0.takesText ? " (needs text, as in «\($0.phrase)»)" : "")" }.joined(separator: "\n")
        func entry(_ arguments: AppTool.Arguments) -> AyudanteEntry? { entries.first { $0.id == arguments["id"] } }
        return AppTool(name: "run_command", description: "Runs one of the user's shortcuts or a plugin's command, on the active computer:\n" + list,
                       parameters: [.init(name: "id", description: "The id in the list.", choices: entries.map(\.id)),
                                    .init(name: "text", description: "Only for commands that need text.", required: false)],
                       // The runner writes its commands in the Historial.
                       symbol: "command", acts: false,
                       // An Atajo may press Enter.
                       needsConfirmation: { typed.text && entry($0)?.command.isShortcut == true },
                       step: { entry($0)?.title ?? "" }, run: { arguments in
            guard let command = entry(arguments)?.command(args: arguments) else { throw AppToolMistake("this command needs text") }
            var ran = true
            try await runner.inOrder { try await runner.perform([command], text: "") { ran = $1; _ = $0 } }
            guard ran else { throw AyudanteFailure.commandFailed }
            return "Done."
        })
    }
}

enum AyudanteFailure: LocalizedError {
    case commandFailed
    var errorDescription: String? { String(localized: "no se pudo ejecutar") }
}

extension AyudanteToolbox.Computers {
    init(link: any BoardLink) {
        self.init(targets: { link.targets }, active: { link.status?.activeTarget }, focus: { link.appInFront(slot: $0) }, apps: { id in
            let asked = Date()
            try await PadRunner.host(HostAction(kind: .refresh), target: id, link: link)
            guard try await waitUntil(deadline: .now + .seconds(4), { link.appsReceived[id].map { $0 >= asked } ?? false }) else { return nil }
            return link.clients[id]?.apps ?? []
        })
    }
}
