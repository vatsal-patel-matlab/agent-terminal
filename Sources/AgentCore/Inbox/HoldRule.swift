import Foundation

/// Decides if a request waits for an answer in the app. Any doubt means no.
public enum HoldRule {
    public struct Situation: Equatable, Sendable {
        /// The hook said that it carries an answer back to Claude.
        public var canAnswer: Bool
        /// The pane is open and the event belongs to its agent.
        public var isAccepted: Bool
        public var isOnScreen: Bool
        public var heldCount: Int
        /// You use the phone, so nobody sees the tab even when it is on screen.
        public var isAway: Bool

        public init(canAnswer: Bool, isAccepted: Bool, isOnScreen: Bool, heldCount: Int, isAway: Bool = false) {
            self.canAnswer = canAnswer
            self.isAccepted = isAccepted
            self.isOnScreen = isOnScreen
            self.heldCount = heldCount
            self.isAway = isAway
        }
    }

    /// What to hold, or nil when Claude must ask in the tab.
    public static func content(of event: HookEvent, body: Data, in situation: Situation) -> HeldRequest.Content? {
        guard situation.canAnswer, situation.isAccepted, !situation.isOnScreen || situation.isAway,
              situation.heldCount < HeldRequests.limit
        else { return nil }
        switch event.kind {
        case .permissionRequest(let toolName?, let mode)
            where mode != "dontAsk" && toolName != ToolName.plan && toolName != ToolName.question:
            let fields = fields(of: body)
            return .tool(ToolRequest(
                toolName: toolName, input: fields["tool_input"], folder: fields["cwd"] as? String
            ))
        case .preToolUse(ToolName.question):
            return QuestionForm(input: fields(of: body)["tool_input"]).map(HeldRequest.Content.question)
        default:
            return nil
        }
    }

    private static func fields(of body: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    }
}
