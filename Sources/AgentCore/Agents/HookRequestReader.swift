import Foundation

public struct HookRequestReader {
    public enum Result: Equatable, Sendable {
        case needMore
        case complete(paneID: String, body: Data, canAnswer: Bool)
        case browser(paneID: String, body: Data)
        case status(paneID: String, body: Data)
        case bad(status: Int)
    }

    private var buffer = Data()
    private var outcome: Result?

    public init() {}

    public mutating func append(_ data: Data) -> Result {
        if let outcome {
            return outcome
        }
        buffer.append(contentsOf: data)
        let result = parse()
        if case .needMore = result {
            return result
        }
        outcome = result
        buffer = Data()
        return result
    }

    private func parse() -> Result {
        guard let separator = buffer.range(of: Self.headerSeparator) else {
            if buffer.count > AgentTerminalHook.maxHeaderBytes {
                return .bad(status: 400)
            }
            return .needMore
        }
        let headerBytes = buffer[buffer.startIndex..<separator.lowerBound]
        guard let headerText = String(data: Data(headerBytes), encoding: .utf8) else {
            return .bad(status: 400)
        }
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false).map(String.init)
        guard let requestLine = lines.first else {
            return .bad(status: 400)
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 2 else {
            return .bad(status: 400)
        }
        let path = parts[1]
        let paths = [AgentTerminalHook.requestPath, AgentTerminalHook.browserPath, ClaudeStatusLine.requestPath]
        guard parts[0] == "POST", paths.contains(path) else {
            return .bad(status: 400)
        }

        var contentLength: Int?
        var paneID: String?
        var canAnswer = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else {
                continue
            }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if name == "transfer-encoding" {
                return .bad(status: 400)
            }
            if name == "content-length" {
                if contentLength != nil {
                    return .bad(status: 400)
                }
                guard let length = parseLength(value) else {
                    return .bad(status: 400)
                }
                contentLength = length
            }
            if name == AgentTerminalHook.paneHeader.lowercased() {
                paneID = value
            }
            if name == AgentTerminalHook.canAnswerHeader.lowercased() {
                canAnswer = value == "1"
            }
        }
        guard let length = contentLength else {
            return .bad(status: 400)
        }
        if length > AgentTerminalHook.maxBodyBytes {
            return .bad(status: 413)
        }
        guard let paneID, !paneID.isEmpty else {
            return .bad(status: 400)
        }
        let bodyStart = separator.upperBound
        let available = buffer.distance(from: bodyStart, to: buffer.endIndex)
        if available < length {
            return .needMore
        }
        let bodyEnd = buffer.index(bodyStart, offsetBy: length)
        let body = Data(buffer[bodyStart..<bodyEnd])
        switch path {
        case AgentTerminalHook.browserPath: return .browser(paneID: paneID, body: body)
        case ClaudeStatusLine.requestPath: return .status(paneID: paneID, body: body)
        default: return .complete(paneID: paneID, body: body, canAnswer: canAnswer)
        }
    }

    private func parseLength(_ value: String) -> Int? {
        guard !value.isEmpty, value.unicodeScalars.allSatisfy({ CharacterSet.decimalDigits.contains($0) }) else {
            return nil
        }
        return Int(value)
    }

    private static let headerSeparator = Data([13, 10, 13, 10])
}
