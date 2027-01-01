import Foundation

/// All agents share one browser. While one uses it, the page must not change under it.
public struct BrowserTurn: Sendable {
    /// Claude thinks between two commands, so its turn goes on for a while.
    public static let idleLimit: TimeInterval = 30
    private var holder: (pane: PaneID, lastUsed: Date)?

    public init() {}

    /// False while another agent has its turn.
    public mutating func take(by pane: PaneID, at now: Date) -> Bool {
        if let holder, holder.pane != pane, now.timeIntervalSince(holder.lastUsed) < Self.idleLimit { return false }
        holder = (pane, now)
        return true
    }

    /// A closed terminal does not keep others waiting.
    public mutating func end(for pane: PaneID) {
        if holder?.pane == pane { holder = nil }
    }
}
