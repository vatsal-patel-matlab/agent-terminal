import Foundation

/// The bytes that Claude reads as the user's decision.
public enum ClaudeReply {
    /// No decision: Claude asks in the tab.
    public static let release = Data()

    public static func allow() -> Data {
        permission(["behavior": "allow"])
    }

    public static func deny(reason: String) -> Data {
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return permission(reason.isEmpty ? ["behavior": "deny"] : ["behavior": "deny", "message": reason])
    }

    /// Nil when an answer is missing.
    public static func answer(_ form: QuestionForm, _ choices: [QuestionForm.Choice]) -> Data? {
        form.answeredInput(choices).map {
            encode(["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": $0])
        }
    }

    private static func permission(_ decision: [String: String]) -> Data {
        encode(["hookEventName": "PermissionRequest", "decision": decision])
    }

    private static func encode(_ output: [String: Any]) -> Data {
        // If this ever fails, Claude gets no decision and asks in the tab.
        (try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": output])) ?? release
    }
}
