import Foundation

public enum AgentTerminalHook {
    public static let marker = "agent-terminal-hook"
    public static let requestPath = "/\(marker)"
    public static let paneHeader = "X-Agent-Tab"
    /// Sent only by a hook that passes our reply on to Claude.
    public static let canAnswerHeader = "X-Agent-Can-Answer"
    /// Carries a phone session's token.
    public static let phoneHeader = "X-Agent-Phone"
    /// Sent only by a phone session's guard hook, which blocks the tool call when we do not reply.
    public static let guardHeader = "X-Agent-Guard"
    public static let socketEnvironmentKey = "AGENT_TERMINAL_SOCK"
    public static let paneEnvironmentKey = "AGENT_TERMINAL_PANE"
    public static let maxBodyBytes = 10 * 1024 * 1024
    public static let maxHeaderBytes = 16 * 1024
}

enum ToolName {
    static let question = "AskUserQuestion"
    static let plan = "ExitPlanMode"
    static let helper = "Agent"
    /// JavaScript regex: every tool name except AskUserQuestion.
    static let everyToolExceptQuestion = "^(?!AskUserQuestion$)"
}

/// Limits for short tool fields kept on a hook event. Never file contents or command output.
enum HookToolLimits {
    static let fieldLimit = 200
    static let exitCodePrefix = "Exit code "
}

/// One batch of the text that Claude writes. Only phone sessions ask for it. Never logged.
public struct PhoneMessagePart: Equatable, Sendable {
    public var messageID: String
    public var index: Int
    public var isFinal: Bool
    public var delta: String

    public init(messageID: String, index: Int, isFinal: Bool, delta: String) {
        self.messageID = messageID
        self.index = index
        self.isFinal = isFinal
        self.delta = delta
    }

    init?(_ fields: [String: Any]) {
        guard let messageID = fields["message_id"] as? String, !messageID.isEmpty,
              let index = fields["index"] as? Int, let delta = fields["delta"] as? String
        else { return nil }
        self.init(messageID: messageID, index: index, isFinal: fields["final"] as? Bool ?? false, delta: delta)
    }
}

public struct HookEvent: Equatable, Sendable {
    public let sessionID: String
    public let agentID: String?
    public let kind: Kind
    /// Short text for an alert. Passed on once, never kept or logged.
    public let alertText: String?
    /// The submitted prompt. `ActivityLog` keeps it in memory for the conversation. Never logged.
    public let promptText: String?
    /// Claude's last message on Stop. Kept in memory until the pane closes. Never logged.
    public let lastMessage: String?
    /// Working folder from the hook. Empty or wrong type is ignored.
    public let workingDirectory: String?
    /// Short tool fields only. File contents, edit text and command output are never kept.
    public let tool: ToolFields
    /// StopFailure error type, such as `rate_limit`. Other events leave this empty.
    public let failureKind: String?

    public enum Kind: Equatable, Sendable {
        case sessionStart(source: String?)
        case userPromptSubmit
        case preToolUse(toolName: String?)
        case permissionRequest(toolName: String?, permissionMode: String?)
        case notification(type: String?)
        case postToolUse
        case postToolUseFailure
        case stop(hasBackgroundTasks: Bool)
        case stopFailure
        case interrupt
        case sessionEnd
        case messageDisplay(PhoneMessagePart)
        case unknown(name: String)
    }

    public var isMainAgent: Bool { agentID == nil }

    public var logName: String {
        switch kind {
        case .sessionStart: return "SessionStart"
        case .userPromptSubmit: return "UserPromptSubmit"
        case .preToolUse: return "PreToolUse"
        case .permissionRequest: return "PermissionRequest"
        case .notification: return "Notification"
        case .postToolUse: return "PostToolUse"
        case .postToolUseFailure: return "PostToolUseFailure"
        case .stop: return "Stop"
        case .stopFailure: return "StopFailure"
        case .interrupt: return "Interrupt"
        case .sessionEnd: return "SessionEnd"
        case .messageDisplay: return "MessageDisplay"
        case .unknown(let name): return name
        }
    }

    public init(
        sessionID: String, agentID: String?, kind: Kind, alertText: String? = nil,
        promptText: String? = nil, lastMessage: String? = nil, workingDirectory: String? = nil,
        tool: ToolFields = ToolFields(), failureKind: String? = nil
    ) {
        self.sessionID = sessionID
        self.agentID = agentID
        self.kind = kind
        self.alertText = alertText
        self.promptText = promptText
        self.lastMessage = lastMessage
        self.workingDirectory = workingDirectory
        self.tool = tool
        self.failureKind = failureKind
    }

    public static func parse(_ data: Data) -> HookEvent? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        guard let sessionID = nonemptyString(object["session_id"]),
              let name = nonemptyString(object["hook_event_name"])
        else {
            return nil
        }
        let agentID = nonemptyString(object["agent_id"])
        let kind: Kind
        switch name {
        case "SessionStart":
            kind = .sessionStart(source: stringValue(object["source"]))
        case "UserPromptSubmit":
            kind = .userPromptSubmit
        case "PreToolUse":
            kind = .preToolUse(toolName: stringValue(object["tool_name"]))
        case "PermissionRequest":
            kind = .permissionRequest(
                toolName: stringValue(object["tool_name"]),
                permissionMode: stringValue(object["permission_mode"])
            )
        case "Notification":
            kind = .notification(type: stringValue(object["notification_type"]))
        case "PostToolUse":
            kind = .postToolUse
        case "PostToolUseFailure":
            kind = .postToolUseFailure
        case "Stop":
            kind = .stop(hasBackgroundTasks: hasWork(object["background_tasks"]))
        case "StopFailure":
            kind = .stopFailure
        case "Interrupt":
            kind = .interrupt
        case "SessionEnd":
            kind = .sessionEnd
        case "MessageDisplay":
            kind = PhoneMessagePart(object).map(Kind.messageDisplay) ?? .unknown(name: name)
        default:
            kind = .unknown(name: name)
        }
        return HookEvent(
            sessionID: sessionID, agentID: agentID, kind: kind,
            alertText: AlertText.body(for: kind, fields: object),
            promptText: stringValue(object["prompt"]),
            lastMessage: stringValue(object["last_assistant_message"]),
            workingDirectory: nonemptyString(object["cwd"]),
            tool: ToolFields.parse(object, eventName: name),
            failureKind: name == "StopFailure" ? shortField(object["error"]) : nil
        )
    }

    private static func stringValue(_ value: Any?) -> String? {
        value as? String
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }

    fileprivate static func shortField(_ value: Any?) -> String? {
        guard let text = nonemptyString(value) else { return nil }
        if text.count <= HookToolLimits.fieldLimit { return text }
        return String(text.prefix(HookToolLimits.fieldLimit))
    }

    /// A tool failure keeps only the first useful line, never command output.
    fileprivate static func firstUsefulLine(_ value: Any?) -> String? {
        guard let text = nonemptyString(value) else { return nil }
        var fallback: String?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if fallback == nil { fallback = trimmed }
            if trimmed.hasPrefix(HookToolLimits.exitCodePrefix) { continue }
            return shortField(trimmed)
        }
        return shortField(fallback)
    }

    /// A dev server or a watcher may run for ever, so it does not keep Claude "working".
    private static func hasWork(_ value: Any?) -> Bool {
        guard let tasks = value as? [Any] else { return false }
        return tasks.contains { task in
            let type = (task as? [String: Any])?["type"] as? String
            return type != "shell" && type != "monitor"
        }
    }
}

/// The few tool fields the timeline needs. Contents of files and command output are dropped.
public struct ToolFields: Equatable, Sendable {
    public var name: String?
    public var useID: String?
    public var command: String?
    public var filePath: String?
    public var path: String?
    public var pattern: String?
    public var url: String?
    public var query: String?
    public var toolDescription: String?
    public var durationMs: Int?
    /// First useful line of a tool failure. Empty on other events.
    public var error: String?
    public var isBackground: Bool

    public init(
        name: String? = nil, useID: String? = nil, command: String? = nil, filePath: String? = nil,
        path: String? = nil, pattern: String? = nil, url: String? = nil, query: String? = nil,
        toolDescription: String? = nil, durationMs: Int? = nil, error: String? = nil,
        isBackground: Bool = false
    ) {
        self.name = name
        self.useID = useID
        self.command = command
        self.filePath = filePath
        self.path = path
        self.pattern = pattern
        self.url = url
        self.query = query
        self.toolDescription = toolDescription
        self.durationMs = durationMs
        self.error = error
        self.isBackground = isBackground
    }

    /// Path shown for a file tool: `file_path`, otherwise `path`.
    public var shownPath: String? { filePath ?? path }

    static func parse(_ object: [String: Any], eventName: String) -> ToolFields {
        let input = object["tool_input"] as? [String: Any] ?? [:]
        return ToolFields(
            name: HookEvent.shortField(object["tool_name"]),
            useID: nonempty(object["tool_use_id"]),
            command: HookEvent.shortField(input["command"]),
            filePath: HookEvent.shortField(input["file_path"]),
            path: HookEvent.shortField(input["path"]),
            pattern: HookEvent.shortField(input["pattern"]),
            url: HookEvent.shortField(input["url"]),
            query: HookEvent.shortField(input["query"]),
            toolDescription: HookEvent.shortField(input["description"]),
            durationMs: intValue(object["duration_ms"]),
            error: eventName == "PostToolUseFailure" ? HookEvent.firstUsefulLine(object["error"]) : nil,
            isBackground: (input["run_in_background"] as? Bool) == true
        )
    }

    private static func nonempty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let number = value as? Int { return number }
        return nil
    }
}
