public enum DashboardAction: String, Equatable, Sendable {
    case openTab, tryIt, review, merge, handOff, stop, startNow, edit, remove, reopen
}

/// Which buttons the Agents page offers for one agent or task.
public struct DashboardControls: Equatable, Sendable {
    /// Always visible.
    public var shown: [DashboardAction]
    /// In the menu behind them.
    public var more: [DashboardAction]

    public static func agent(isFinished: Bool, inGit: Bool, hasOwnBranch: Bool) -> DashboardControls {
        var shown: [DashboardAction] = [.openTab, .tryIt]
        if inGit { shown.append(.review) }
        if isFinished, hasOwnBranch { shown.append(.merge) }
        return DashboardControls(shown: shown, more: [.handOff, .stop])
    }

    public static func task(isStopped: Bool, canReopen: Bool) -> DashboardControls {
        guard isStopped else { return DashboardControls(shown: [.startNow, .edit, .remove], more: []) }
        return DashboardControls(shown: [canReopen ? .reopen : .startNow, .remove], more: [])
    }
}

/// What happens to a message that is written on the Agents page.
public enum MessageDelivery: Equatable, Sendable {
    case now
    case afterThisTurn
    /// Claude can show a menu after an error, and a pasted text would choose something in it.
    case openTheTab

    public init?(status: AgentStatus) {
        switch status {
        case .ready, .done: self = .now
        case .working, .waitingPermission, .askingQuestion: self = .afterThisTurn
        case .failed: self = .openTheTab
        case .noAgent: return nil
        }
    }
}
