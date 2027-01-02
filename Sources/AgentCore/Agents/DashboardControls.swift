public enum DashboardAction: String, Equatable, Sendable {
    case openTab, tryIt, moveToCopy, handOff, stop, startNow, edit, remove, reopen, removeWorktree
}

/// Which buttons the Agents page offers for one agent or task.
public struct DashboardControls: Equatable, Sendable {
    /// Always visible.
    public var shown: [DashboardAction]
    /// In the menu behind them.
    public var more: [DashboardAction]

    /// Changes have their own page, and merging is the next step of the branch.
    public static func agent(isStarting: Bool, canMove: Bool = false) -> DashboardControls {
        guard !isStarting else { return DashboardControls(shown: [.openTab, .stop], more: []) }
        return DashboardControls(shown: [.tryIt, .openTab, .stop], more: (canMove ? [.moveToCopy] : []) + [.handOff])
    }

    /// A worktree in which no agent works.
    public static func worktree(hasTab: Bool) -> DashboardControls {
        DashboardControls(shown: hasTab ? [.reopen, .openTab] : [.reopen], more: [.removeWorktree])
    }

    public static func task(isStopped: Bool, canReopen: Bool) -> DashboardControls {
        guard isStopped else { return DashboardControls(shown: [.startNow, .edit, .remove], more: []) }
        return DashboardControls(shown: [canReopen ? .reopen : .startNow, .remove], more: [])
    }
}

/// What happens to a message that the app writes to Claude.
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
