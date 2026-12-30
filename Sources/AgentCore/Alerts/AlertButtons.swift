import Foundation

/// Which buttons a notification may show. Allow only when the whole command is readable.
public enum AlertButtons {
    public static let commandLimit = 80
    public static let bashKeys: Set<String> = ["command", "description", "timeout"]

    public enum Kind: Equatable, Sendable {
        case allowDeny
        case review
        case answer
        case reply
        case none
    }

    public static func kind(
        status: AgentStatus, held: HeldRequest?, alertBody: String?, previewsHidden: Bool
    ) -> Kind {
        switch status {
        case .done:
            return .reply
        case .failed, .noAgent, .ready, .working:
            return .none
        case .waitingPermission, .askingQuestion:
            guard let held else { return .none }
            switch held.content {
            case .question:
                return .answer
            case .tool(let request):
                return mayAllow(request, alertBody: alertBody, previewsHidden: previewsHidden) ? .allowDeny : .review
            }
        }
    }

    public static func mayAllow(_ request: ToolRequest, alertBody: String?, previewsHidden: Bool) -> Bool {
        guard !previewsHidden, request.canAllow, request.toolName == "Bash",
              request.inputKeys.isSubset(of: bashKeys),
              let command = request.originalCommand,
              !command.contains(where: \.isNewline),
              command.count <= commandLimit,
              !VisibleText.hasHidden(command),
              alertBody == "Run: \(command)"
        else { return false }
        return true
    }
}
