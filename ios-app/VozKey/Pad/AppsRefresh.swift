import Foundation

/// Asking the desktop clients for their open apps (action 14) and following the answer:
/// a client sends the list only when asked, so the screen shows where the request stands.
@MainActor @Observable
final class AppsRefresh {
    enum Phase: Equatable {
        case idle
        case updating
        case updated
        case boardOff
        case failed(String)
        case noAnswer
        case incomplete
    }

    /// When the latest complete list and the latest broken one arrived, over every client.
    struct Arrivals: Equatable {
        var received: Date?
        var broken: Date?
    }

    private(set) var phase: Phase = .idle
    private let timeout: Duration
    private let poll: Duration

    init(timeout: Duration = .seconds(5), poll: Duration = .milliseconds(100)) {
        self.timeout = timeout
        self.poll = poll
    }

    /// Sends the request and waits for a list newer than it, until `timeout`.
    func refresh(link: any BoardSender, ready: Bool, arrivals: () -> Arrivals, now: () -> Date = Date.init) async {
        guard phase != .updating else { return }
        guard ready else {
            phase = .boardOff
            return
        }
        phase = .updating
        let asked = now()
        do {
            try await PadRunner.host(HostAction(kind: .refresh), link: link)
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }
        let deadline = ContinuousClock.now + timeout
        var sawBroken = false
        while ContinuousClock.now < deadline {
            let seen = arrivals()
            if let received = seen.received, received >= asked {
                phase = .updated
                return
            }
            if let broken = seen.broken, broken >= asked { sawBroken = true }
            try? await Task.sleep(for: poll)
        }
        phase = sawBroken ? .incomplete : .noAnswer
    }
}

extension AppsRefresh {
    /// "Actualizada hace …" in whole minutes, so the screen redraws once a minute, not every second.
    nonisolated static func updatedAgo(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        switch minutes {
        case ..<1: return String(localized: "Actualizada hace menos de un minuto")
        case 1: return String(localized: "Actualizada hace 1 minuto")
        case ..<60: return String(localized: "Actualizada hace \(minutes) minutos")
        case 60..<120: return String(localized: "Actualizada hace 1 hora")
        default: return String(localized: "Actualizada hace \(minutes / 60) horas")
        }
    }
}

extension VozKeyLink {
    var appsArrivals: AppsRefresh.Arrivals {
        AppsRefresh.Arrivals(received: appsReceived.values.max(), broken: appsBroken.values.max())
    }
}
