import Foundation

/// One thing the Ayudante did, as the card shows it.
struct AyudanteStep: Identifiable, Equatable {
    enum State: Equatable { case running, done, failed(String) }
    let id = UUID()
    let title: String
    let symbol: String
    var state = State.running
}

/// One request of the user while the model works on it: runs the Herramientas it calls, one at a time,
/// and stops at the limit, at a failure, at a «no» or when the user says so.
final class AyudanteRun {
    enum Halt: Equatable {
        case stopped, refused, tooManySteps, outOfTime
        case failed(step: String, reason: String)
    }

    static let maxCalls = 8

    private(set) var steps: [AyudanteStep] = [] { didSet { onChange(steps) } }
    private(set) var halt: Halt?
    /// The user is being asked, which does not count as time of the request.
    private(set) var asking = false

    private let tools: [String: AppTool]
    private let confirm: (String) async -> Bool
    private let log: (String, String?) -> Void
    private let onChange: ([AyudanteStep]) -> Void
    private var calls = 0
    private var tail: Task<String, Never>?

    init(tools: [AppTool], confirm: @escaping (String) async -> Bool, log: @escaping (String, String?) -> Void = { _, _ in },
         onChange: @escaping ([AyudanteStep]) -> Void = { _ in }) {
        self.tools = Dictionary(tools.map { ($0.name, $0) }) { first, _ in first }
        self.confirm = confirm
        self.log = log
        self.onChange = onChange
    }

    func stop(_ reason: Halt = .stopped) { if halt == nil { halt = reason } }

    /// What the model reads as the result. Calls made at once wait for each other: the order matters on a keyboard.
    func call(_ name: String, _ arguments: AppTool.Arguments) async -> String {
        let previous = tail
        let job = Task {
            _ = await previous?.value
            return await self.run(name, arguments)
        }
        tail = job
        return await job.value
    }

    private static let ended = "The request has ended. Do not call more tools; answer the user."

    private func run(_ name: String, _ arguments: AppTool.Arguments) async -> String {
        guard halt == nil else { return Self.ended }
        guard calls < Self.maxCalls else {
            stop(.tooManySteps)
            return Self.ended
        }
        calls += 1
        guard let tool = tools[name] else { return "Error: there is no tool \(name)." }
        let arguments = arguments.filter { !$0.value.isEmpty }
        for parameter in tool.parameters {
            guard let value = arguments[parameter.name] else {
                if parameter.required { return "Error: \(parameter.name) is missing." }
                continue
            }
            if !parameter.choices.isEmpty, !parameter.choices.contains(value) {
                return "Error: \(parameter.name) must be one of \(parameter.choices.joined(separator: ", "))."
            }
        }
        let title = tool.step(arguments)
        if tool.needsConfirmation(arguments) {
            asking = true
            let yes = await confirm(title)
            asking = false
            guard halt == nil else { return Self.ended }
            guard yes else {
                stop(.refused)
                return "The user said no. " + Self.ended
            }
        }
        let step = AyudanteStep(title: title, symbol: tool.symbol)
        steps.append(step)
        do {
            let result = try await tool.run(arguments)
            finish(step, .done)
            if tool.acts { log(title, nil) }
            return result
        } catch let mistake as AppToolMistake {
            steps.removeAll { $0.id == step.id }
            return "Error: \(mistake.message)"
        } catch {
            let reason = error.localizedDescription
            finish(step, .failed(reason))
            log(title, reason)
            stop(.failed(step: title, reason: reason))
            return "Failed: \(reason). " + Self.ended
        }
    }

    private func finish(_ step: AyudanteStep, _ state: AyudanteStep.State) {
        guard let index = steps.firstIndex(where: { $0.id == step.id }) else { return }
        steps[index].state = state
    }
}
