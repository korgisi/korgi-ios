import Foundation

/// Defensive decoder for AI SDK v5/v6 UI message stream chunks (`x-vercel-ai-ui-message-stream: v1`).
/// Unknown chunk types decode into `.unknown` so newer server events never crash the client.
public enum StreamChunk: Equatable, Hashable, Sendable {
    case start(messageId: String?)
    case textStart(id: String)
    case textDelta(id: String, delta: String)
    case textEnd(id: String)
    case reasoningStart(id: String)
    case reasoningDelta(id: String, delta: String)
    case reasoningEnd(id: String)
    case toolInputAvailable(toolCallId: String, toolName: String, input: JSONValue)
    case toolOutputAvailable(toolCallId: String, output: JSONValue)
    case data(type: String, id: String?, data: JSONValue)
    case finish(finishReason: String?)
    case error(message: String)
    case unknown(type: String, raw: [String: JSONValue])

    public static func decode(from jsonString: String) throws -> StreamChunk {
        try decode(from: Data(jsonString.utf8))
    }

    public static func decode(from jsonData: Data) throws -> StreamChunk {
        let raw = try KorgiCoding.makeDecoder().decode([String: JSONValue].self, from: jsonData)
        return parse(raw)
    }

    public static func parse(_ raw: [String: JSONValue]) -> StreamChunk {
        let type = raw["type"]?.stringValue ?? ""
        switch type {
        case "start":
            return .start(messageId: raw["messageId"]?.stringValue)

        case "text-start":
            return .textStart(id: raw["id"]?.stringValue ?? "default-text")

        case "text-delta":
            let id = raw["id"]?.stringValue ?? "default-text"
            let delta = raw["delta"]?.stringValue ?? raw["textDelta"]?.stringValue ?? ""
            return .textDelta(id: id, delta: delta)

        case "text-end":
            return .textEnd(id: raw["id"]?.stringValue ?? "default-text")

        case "reasoning-start":
            return .reasoningStart(id: raw["id"]?.stringValue ?? "default-reasoning")

        case "reasoning-delta":
            let id = raw["id"]?.stringValue ?? "default-reasoning"
            let delta = raw["delta"]?.stringValue ?? raw["textDelta"]?.stringValue ?? ""
            return .reasoningDelta(id: id, delta: delta)

        case "reasoning-end":
            return .reasoningEnd(id: raw["id"]?.stringValue ?? "default-reasoning")

        case "tool-input-available":
            let callId = raw["toolCallId"]?.stringValue ?? ""
            let toolName = raw["toolName"]?.stringValue ?? "unknown"
            let input = raw["input"] ?? .object([:])
            return .toolInputAvailable(toolCallId: callId, toolName: toolName, input: input)

        case "tool-output-available":
            let callId = raw["toolCallId"]?.stringValue ?? ""
            let output = raw["output"] ?? .null
            return .toolOutputAvailable(toolCallId: callId, output: output)

        case "finish":
            return .finish(finishReason: raw["finishReason"]?.stringValue)

        case "error":
            let message = raw["errorText"]?.stringValue
                ?? raw["message"]?.stringValue
                ?? raw["error"]?.stringValue
                ?? "An error occurred while generating the response."
            return .error(message: message)

        default:
            if type.hasPrefix("data-") {
                let id = raw["id"]?.stringValue ?? raw["data"]?["id"]?.stringValue
                let payload = raw["data"] ?? .null
                return .data(type: type, id: id, data: payload)
            }
            return .unknown(type: type, raw: raw)
        }
    }
}
