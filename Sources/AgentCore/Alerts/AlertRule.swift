public enum AlertSound: Equatable, Sendable {
    case needsYou
    case finished
}

public enum AlertDecision: Equatable, Sendable {
    case show(AlertSound)
    case remove
}

/// Every status change either shows the pane's one alert or removes it.
public enum AlertRule {
    public static func decide(_ change: StatusChange, isOnScreen: Bool) -> AlertDecision {
        guard change.from != change.to, !isOnScreen else { return .remove }
        switch change.to {
        case .waitingPermission, .askingQuestion, .failed: return .show(.needsYou)
        case .done: return .show(.finished)
        case .noAgent, .ready, .working: return .remove
        }
    }
}
