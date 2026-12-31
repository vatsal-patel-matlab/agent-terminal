import Foundation

public enum AgentTerminalHook {
    public static let marker = "agent-terminal-hook"
    public static let requestPath = "/\(marker)"
    public static let paneHeader = "X-Agent-Tab"
    /// Sent only by a hook that passes our reply on to Claude.
    public static let canAnswerHeader = "X-Agent-Can-Answer"
    public static let socketEnvironmentKey = "AGENT_TERMINAL_SOCK"
    public static let paneEnvironmentKey = "AGENT_TERMINAL_PANE"
    public static let maxBodyBytes = 10 * 1024 * 1024
    public static let maxHeaderBytes = 16 * 1024
}

enum ToolName {
    static let question = "AskUserQuestion"
    static let plan = "ExitPlanMode"
}

public struct HookEvent: Equatable, Sendable {
    public let sessionID: String
    public let agentID: String?
    public let kind: Kind
    /// Short text for an alert. Passed on once, never kept or logged.
    public let alertText: String?
    /// The submitted prompt. Passed on once, never kept or logged.
    public let promptText: String?
    /// Claude's last message on Stop. Passed on once, never kept or logged.
    public let lastMessage: String?
    /// Working folder from the hook. Empty or wrong type is ignored.
    public let workingDirectory: String?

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
        case .unknown(let name): return name
        }
    }

    public init(
        sessionID: String, agentID: String?, kind: Kind, alertText: String? = nil,
        promptText: String? = nil, lastMessage: String? = nil, workingDirectory: String? = nil
    ) {
        self.sessionID = sessionID
        self.agentID = agentID
        self.kind = kind
        self.alertText = alertText
        self.promptText = promptText
        self.lastMessage = lastMessage
        self.workingDirectory = workingDirectory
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
        default:
            kind = .unknown(name: name)
        }
        return HookEvent(
            sessionID: sessionID, agentID: agentID, kind: kind,
            alertText: AlertText.body(for: kind, fields: object),
            promptText: stringValue(object["prompt"]),
            lastMessage: stringValue(object["last_assistant_message"]),
            workingDirectory: nonemptyString(object["cwd"])
        )
    }

    private static func stringValue(_ value: Any?) -> String? {
        value as? String
    }

    private static func nonemptyString(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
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
