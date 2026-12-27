import Foundation
import FoundationModels

/// A Herramienta as Foundation Models calls it.
nonisolated struct ModelTool: FoundationModels.Tool {
    let name: String
    let description: String
    let parameters: GenerationSchema
    let run: @Sendable ([String: String]) async -> String

    init(name: String, description: String, parameters: [AppTool.Parameter], run: @escaping @Sendable ([String: String]) async -> String) throws {
        self.name = name
        self.description = description
        self.run = run
        let properties = parameters.map { parameter in
            DynamicGenerationSchema.Property(
                name: parameter.name, description: parameter.description,
                schema: parameter.choices.isEmpty ? DynamicGenerationSchema(type: String.self)
                    : DynamicGenerationSchema(name: "\(name)_\(parameter.name)", anyOf: parameter.choices),
                isOptional: !parameter.required)
        }
        self.parameters = try GenerationSchema(root: DynamicGenerationSchema(name: "\(name)_arguments", properties: properties), dependencies: [])
    }

    func call(arguments: GeneratedContent) async throws -> String { await run(Self.strings(arguments)) }

    /// The arguments as text: a model may give a number or a boolean where text goes.
    static func strings(_ content: GeneratedContent) -> [String: String] {
        guard case .structure(let properties, _) = content.kind else { return [:] }
        return properties.compactMapValues { value in
            switch value.kind {
            case .string(let text): text
            case .number(let number): number.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US")))
            case .bool(let bool): String(bool)
            default: nil
            }
        }
    }
}

extension ExternalModel {
    /// The chat with Herramientas: each answer may call some; their results go back until it answers with text.
    /// `call` limits how many run, and after that the model gets a last turn to answer.
    func converse(_ question: String, instructions: String, tools: [AppTool], call: (String, [String: String]) async -> String) async throws -> String {
        var messages: [[String: Any]] = [["role": "system", "content": instructions], ["role": "user", "content": question]]
        let functions = tools.map(Self.function)
        for _ in 0...(AyudanteRun.maxCalls + 1) {
            try Task.checkCancellation()
            let message = try await turn(["messages": messages, "tools": functions])
            let calls = message["tool_calls"] as? [[String: Any]] ?? []
            guard !calls.isEmpty else {
                guard let text = message["content"] as? String else { throw Failure.unreadable }
                return PostProcessor.dropThinking(text)
            }
            var said: [String: Any] = ["role": "assistant", "tool_calls": calls]
            said["content"] = message["content"] as? String ?? ""
            messages.append(said)
            for one in calls {
                let function = one["function"] as? [String: Any]
                let result = await call(function?["name"] as? String ?? "", Self.arguments(function?["arguments"]))
                messages.append(["role": "tool", "tool_call_id": one["id"] as? String ?? "", "content": result])
            }
        }
        throw Failure.unreadable
    }

    private static func function(_ tool: AppTool) -> [String: Any] {
        let properties = Dictionary(uniqueKeysWithValues: tool.parameters.map { parameter in
            var schema: [String: Any] = ["type": "string", "description": parameter.description]
            if !parameter.choices.isEmpty { schema["enum"] = parameter.choices }
            return (parameter.name, schema)
        })
        return ["type": "function", "function": [
            "name": tool.name, "description": tool.description,
            "parameters": ["type": "object", "properties": properties, "required": tool.parameters.filter(\.required).map(\.name)] as [String: Any],
        ] as [String: Any]]
    }

    /// The arguments come as JSON text; some servers send the object itself.
    private static func arguments(_ raw: Any?) -> [String: String] {
        let object = raw as? [String: Any]
            ?? (raw as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:]
        return object.compactMapValues { value in (value as? String) ?? (value as? NSNumber)?.stringValue }
    }
}
