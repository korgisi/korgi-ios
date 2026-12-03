import Foundation

public struct SSEFrame: Equatable, Hashable, Sendable {
    public let event: String?
    public let data: String

    public var isDone: Bool {
        data == "[DONE]"
    }

    public init(event: String? = nil, data: String) {
        self.event = event
        self.data = data
    }
}

/// Incremental byte-level Server-Sent Events parser.
///
/// Safely reassembles arbitrary multi-byte UTF-8 sequences split across network chunks,
/// handles both `\n` and `\r\n` line endings, ignores comment/heartbeat lines (`: ...`),
/// joins multi-line `data:` fields with `\n`, and emits frames on blank-line boundaries.
public struct SSEByteParser: Sendable {
    private var lineBuffer: [UInt8] = []
    private var currentEvent: String?
    private var dataLines: [String] = []

    public init() {}

    public mutating func feed(_ data: Data) -> [SSEFrame] {
        feed(Array(data))
    }

    public mutating func feed(_ bytes: [UInt8]) -> [SSEFrame] {
        var emitted: [SSEFrame] = []

        for byte in bytes {
            if byte == 0x0A { // '\n'
                if lineBuffer.last == 0x0D { // strip '\r' from CRLF
                    lineBuffer.removeLast()
                }
                let line = String(decoding: lineBuffer, as: UTF8.self)
                lineBuffer.removeAll(keepingCapacity: true)
                if let frame = processLine(line) {
                    emitted.append(frame)
                }
            } else {
                lineBuffer.append(byte)
            }
        }

        return emitted
    }

    /// Flushes any trailing line/frame at EOF.
    public mutating func finish() -> [SSEFrame] {
        var emitted: [SSEFrame] = []
        if !lineBuffer.isEmpty {
            if lineBuffer.last == 0x0D {
                lineBuffer.removeLast()
            }
            let line = String(decoding: lineBuffer, as: UTF8.self)
            lineBuffer.removeAll(keepingCapacity: false)
            if let frame = processLine(line) {
                emitted.append(frame)
            }
        }
        if let frame = flushFrame() {
            emitted.append(frame)
        }
        return emitted
    }

    private mutating func processLine(_ line: String) -> SSEFrame? {
        if line.isEmpty {
            return flushFrame()
        }
        // Comment / heartbeat line (e.g. ": heartbeat", ": keepalive")
        if line.hasPrefix(":") {
            return nil
        }

        let field: String
        let value: String
        if let colonIndex = line.firstIndex(of: ":") {
            field = String(line[..<colonIndex])
            var afterColon = line.index(after: colonIndex)
            if afterColon < line.endIndex && line[afterColon] == " " {
                afterColon = line.index(after: afterColon)
            }
            value = String(line[afterColon...])
        } else {
            field = line
            value = ""
        }

        switch field {
        case "event":
            currentEvent = value
        case "data":
            dataLines.append(value)
        default:
            break
        }
        return nil
    }

    private mutating func flushFrame() -> SSEFrame? {
        guard !dataLines.isEmpty else {
            currentEvent = nil
            return nil
        }
        let frame = SSEFrame(
            event: currentEvent,
            data: dataLines.joined(separator: "\n")
        )
        currentEvent = nil
        dataLines.removeAll(keepingCapacity: true)
        return frame
    }
}
