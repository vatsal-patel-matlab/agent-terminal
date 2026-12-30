import Foundation

/// Makes the short texts of an alert from untrusted event fields. Nothing here is logged or kept.
public enum AlertText {
    public static let bodyLimit = 150
    public static let placeLimit = 80
    /// A message can be 10 MB. Only its start can ever be shown.
    private static let readLimit = 1000

    public static func title(for status: AgentStatus) -> String? {
        switch status {
        case .waitingPermission: return "Claude needs your permission"
        case .askingQuestion: return "Claude has a question"
        case .done: return "Claude is done"
        case .failed: return "Claude stopped with an error"
        case .noAgent, .ready, .working: return nil
        }
    }

    public static func fallbackBody(for status: AgentStatus) -> String {
        switch status {
        case .done: return "Open the tab to see the result."
        case .failed: return "Open the tab to see the error."
        default: return "Open the tab to answer."
        }
    }

    /// Where the agent runs, such as "hobson · api server".
    public static func place(folder: String, home: String, tab: String) -> String {
        let project = folder == home ? "~" : (folder as NSString).lastPathComponent
        let parts = [project, tab].compactMap { clean($0, limit: placeLimit) }
        return shorten(parts.joined(separator: " · "), limit: placeLimit)
    }

    static func body(for kind: HookEvent.Kind, fields: [String: Any]) -> String? {
        switch kind {
        case .permissionRequest(let toolName, _):
            return permissionBody(toolName: toolName, input: fields["tool_input"])
        case .preToolUse(let toolName) where toolName == ToolName.question:
            return questionBody(input: fields["tool_input"])
        case .notification:
            return clean(fields["message"], limit: bodyLimit)
        case .stop:
            return clean(fields["last_assistant_message"], limit: bodyLimit)
        case .stopFailure:
            return ["last_assistant_message", "error_details", "error"]
                .lazy.compactMap { clean(fields[$0], limit: bodyLimit) }.first
        default:
            return nil
        }
    }

    private static func permissionBody(toolName: String?, input: Any?) -> String? {
        if toolName == ToolName.question { return questionBody(input: input) }
        if toolName == ToolName.plan { return "The plan is ready for you to review." }
        let input = input as? [String: Any] ?? [:]
        if let command = labelled("Run", input["command"]) { return command }
        guard let tool = clean(toolName, limit: bodyLimit) else { return nil }
        let fileName = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent }
        return labelled(tool, fileName) ?? labelled(tool, input["url"]) ?? tool
    }

    private static func labelled(_ label: String, _ value: Any?) -> String? {
        guard let text = clean(value, limit: bodyLimit) else { return nil }
        return shorten("\(label): \(text)", limit: bodyLimit)
    }

    private static func questionBody(input: Any?) -> String? {
        guard let input = input as? [String: Any], let questions = input["questions"] as? [Any],
              let first = questions.first as? [String: Any]
        else { return nil }
        let more = questions.count > 1 ? " (+\(questions.count - 1) more)" : ""
        return clean(first["question"], limit: bodyLimit - more.count).map { $0 + more }
    }

    private static func clean(_ value: Any?, limit: Int) -> String? {
        guard let text = value as? String else { return nil }
        let words = text.prefix(readLimit).unicodeScalars.split { scalar in
            scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
        }
        guard !words.isEmpty else { return nil }
        return shorten(words.map { String($0) }.joined(separator: " "), limit: limit)
    }

    private static func shorten(_ text: String, limit: Int) -> String {
        text.count > limit ? text.prefix(limit - 1) + "…" : text
    }
}
