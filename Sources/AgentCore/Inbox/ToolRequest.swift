import Foundation

/// What a tool wants to do, in parts that show every field of the request.
public struct ToolRequest: Equatable, Sendable {
    public enum Part: Equatable, Sendable {
        case command(String)
        /// Claude's own words about the command. They can be wrong.
        case claudeSays(String)
        case path(String)
        case address(String)
        case removed(String)
        case added(String)
        /// Every field without a view of its own, as JSON.
        case otherFields(String)
    }

    private static let sizeLimit = 200_000

    public let toolName: String
    public let folder: String?
    public let parts: [Part]
    /// False when the request cannot be shown completely.
    public let canAllow: Bool
    /// Original field names. A notification may Allow only a short, known Bash request.
    public let inputKeys: Set<String>
    /// The command as Claude sent it, before hidden characters are shown as codes.
    public let originalCommand: String?

    public init(toolName: String, input: Any?, folder: String?) {
        self.toolName = VisibleText.show(toolName)
        self.folder = folder.map(VisibleText.show)
        guard let fields = input as? [String: Any], let json = Self.json(fields), json.count <= Self.sizeLimit else {
            parts = []
            canAllow = false
            inputKeys = []
            originalCommand = nil
            return
        }
        inputKeys = Set(fields.keys)
        originalCommand = fields["command"] as? String
        var reader = FieldReader(rest: fields)
        let hasMainFields = reader.readMainFields(of: toolName)
        if !reader.rest.isEmpty, let rest = Self.json(reader.rest) {
            reader.parts.append(.otherFields(VisibleText.show(rest)))
        }
        parts = reader.parts
        canAllow = hasMainFields
    }

    private static func json(_ fields: [String: Any]) -> String? {
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: options) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Takes known fields out one by one. What is left is shown as JSON, so nothing gets lost.
private struct FieldReader {
    var rest: [String: Any]
    var parts: [ToolRequest.Part] = []

    /// False when a field is missing that this tool always has.
    mutating func readMainFields(of toolName: String) -> Bool {
        switch toolName {
        case "Bash":
            let hasCommand = take("command", as: ToolRequest.Part.command)
            _ = take("description", as: ToolRequest.Part.claudeSays)
            return hasCommand
        case "Edit":
            let found = [
                take("file_path", as: ToolRequest.Part.path),
                take("old_string", as: ToolRequest.Part.removed),
                take("new_string", as: ToolRequest.Part.added),
            ]
            return !found.contains(false)
        case "Write":
            let found = [take("file_path", as: ToolRequest.Part.path), take("content", as: ToolRequest.Part.added)]
            return !found.contains(false)
        case "WebFetch":
            return take("url", as: ToolRequest.Part.address)
        default:
            return true
        }
    }

    private mutating func take(_ name: String, as part: (String) -> ToolRequest.Part) -> Bool {
        guard let text = rest[name] as? String else { return false }
        rest[name] = nil
        parts.append(part(VisibleText.show(text)))
        return true
    }
}
