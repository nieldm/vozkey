import Foundation

// The parts of the herdr-core API (`hc schema`, OpenRPC, protocol generation 1) the hc plugin uses.
// Fields it does not read are left out; unknown fields are ignored.

/// `hello`: who the core is.
struct HcHello: Decodable, Equatable {
    struct Core: Decodable, Equatable {
        var id: String
        /// The hostname by default: «occulus».
        var name: String
    }
    var generation: Int
    var version: String
    var core: Core
}

/// A program's own status record (OSC 7501). `state`: idle, working, done, blocked or error.
struct HcStatus: Codable, Equatable {
    var state: String
    var app: String?
    var msg: String?
    var title: String?
    /// permission, question or auth, when blocked.
    var kind: String?
}

/// A Terminal de hc. `address` is `t7` here, `piepi/t3` on another machine.
struct HcTerminal: Decodable, Equatable {
    struct Foreground: Decodable, Equatable {
        var name: String
    }
    var address: String
    var name: String?
    var title: String?
    /// live or finished.
    var state: String
    var labels: [String: String]
    /// Where it runs: «/Users/nieldm/Projects/vozkey».
    var cwd: String?
    var status: HcStatus?
    var foreground: Foreground?

    /// The name the user gave it for the voice: the label «voz» (`hc label t7 voz=tests`).
    var voiceName: String? { labels["voz"].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
    /// The voice the user chose for it in its sheet: the label «timbre» (`hc label t7 timbre=male-1`). Nil: Automática.
    var timbre: PluginVoice? { labels["timbre"].flatMap(PluginVoice.init(rawValue:)) }
    /// The voice its own words are said in: the chosen one, else its name's when it is one VozKey gives
    /// (`HcNewAgent.voices`); nil, the voice of «Respuesta hablada».
    var voice: PluginVoice? { timbre ?? HcNewAgent.voice(of: spokenName) }
    /// Herdr's place for it: «vozkey / tab 2».
    var place: String? { labels["where"] }
    /// The tab's own name in Herdr's place: «Pablito» in «lets-vr-vibe-unity / Pablito». Nil for a
    /// one-character name such as «2» and for Herdr's default «tab 2», which say nothing aloud.
    var tabName: String? {
        guard let tab = place?.components(separatedBy: " / ").dropFirst().last?.trimmingCharacters(in: .whitespaces),
              tab.count > 1, tab.range(of: #"^tab \d+$"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return tab
    }
    /// The machine it runs on, nil for the core's own.
    var machine: String? { address.contains("/") ? String(address.split(separator: "/")[0]) : nil }
    /// It runs an Agente: the program reports its status.
    var isAgent: Bool { state == "live" && status != nil }
    /// How it is said aloud: its voice name, else its tab's name, else its name, else its place, else its title, else its address.
    var spokenName: String {
        [voiceName, tabName, name, place, title].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? address
    }
    /// What its Agente is working on, from the title its program gives it: Claude Code names the session's main task
    /// («Descripción de la tarea en el chat»). Nil for a shell, whose title is its prompt.
    var task: String? {
        guard isAgent else { return nil }
        return HcTerminal.task(from: status?.title ?? title, name: spokenName)
    }

    /// `title` without the spinner or mark in front («✳ Arreglar tests» → «Arreglar tests»); nil when it says nothing
    /// more than the Agente's name or a prompt («nieldm@occulus:~/Projects»).
    static func task(from title: String?, name: String) -> String? {
        guard let title else { return nil }
        let text = String(title.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.caseInsensitiveCompare(name) != .orderedSame,
              text.range(of: #"^[^\s@]+@[^\s:]+:"#, options: .regularExpression) == nil else { return nil }
        return text
    }
}

/// A machine the core groups: `name` is what the core calls it, the `piepi` in `piepi/t3`.
/// `state`: connecting, connected, needs_login or unreachable.
struct HcMachine: Decodable, Equatable {
    var name: String
    var state: String
}

/// `terminal.list`. `machines` is missing from cores older than 0.1.23.
struct HcList: Decodable, Equatable {
    var terminals: [HcTerminal]
    var machines: [HcMachine]?
}

/// `machine.list`.
struct HcMachines: Decodable, Equatable {
    var machines: [HcMachine]
}

/// `terminal.read`: the screen plus history, as text.
struct HcRead: Decodable, Equatable {
    var text: String
}

/// `terminal.send`: the program's status word when the text went in.
/// `terminal.put`: where the file landed, as the terminal's machine sees it.
struct HcPut: Decodable, Equatable {
    var path: String
    var bytes: Int
}

struct HcSent: Decodable, Equatable {
    var status: String?
    var turn: Int
}

/// `terminal.interrupt`. `outcome`: stopped, exited, still_working or unknown.
struct HcInterrupted: Decodable, Equatable {
    var outcome: String
    var key: String
}

/// `events.subscribe`: the snapshot; `event` notifications follow on the same connection.
struct HcSubscribed: Decodable, Equatable {
    var seq: Int
    var terminals: [HcTerminal]
}

/// An `event` notification: `{"seq":…,"terminal":"t13","type":"status","data":{"status":{…}}}`.
struct HcEvent: Decodable, Equatable {
    struct Payload: Decodable, Equatable {
        var status: HcStatus?
        var labels: [String: String]?
        var title: String?
    }
    var seq: Int
    var terminal: String
    /// created, lost, restarted, keep, finished, removed, status, turn, title, labels, size or doc.
    var type: String
    var data: Payload?
}

/// Params of the methods it calls, by name.
enum HcParams {
    struct Hello: Encodable { var generation = 1 }
    struct Empty: Encodable {}
    struct Terminal: Encodable { var terminal: String }
    struct Send: Encodable {
        var terminal: String
        var text: String
    }
    /// `terminal.put`: a file beside the terminal, its bytes in base64 (at most 8 MB raw). Types nothing.
    struct Put: Encodable {
        var terminal: String
        var name: String
        var data: String
    }
    /// `terminal.label`: an empty value removes the label.
    struct Label: Encodable {
        var terminal: String
        var labels: [String: String]

        /// Sets «voz» to `name` and «timbre» to `timbre`, or removes each when blank or nil.
        static func voice(_ terminal: String, _ name: String, timbre: PluginVoice?) -> Label {
            Label(terminal: terminal, labels: ["voz": name.trimmingCharacters(in: .whitespaces), "timbre": timbre?.rawValue ?? ""])
        }
    }
    struct Read: Encodable {
        var terminal: String
        var lines = 200
    }
    /// `terminal.run`: a new terminal that belongs to no one and outlives everyone. `on`: the
    /// machine it runs on, nil for the core; `cwd` nil there is that machine's home.
    struct Run: Encodable {
        var argv: [String]
        var on: String?
        var cwd: String?
        var name: String
        var labels: [String: String]
        var noParent = true
        var outliveParent = true

        enum CodingKeys: String, CodingKey {
            case argv, on, cwd, name, labels
            case noParent = "no_parent"
            case outliveParent = "outlive_parent"
        }
    }
}

/// Which notices are said aloud outside a Llamada; the others are only shown. `attention`: an
/// Agente waiting for an answer or failing, not one that is done.
enum HcNotices: String, Codable, CaseIterable, Identifiable {
    case attention, all, none
    var id: Self { self }
}
