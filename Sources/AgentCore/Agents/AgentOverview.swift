public struct AgentSummary: Equatable, Sendable {
    public let pane: PaneID
    public let status: AgentStatus
    public let isUnread: Bool

    public init(pane: PaneID, status: AgentStatus, isUnread: Bool) {
        self.pane = pane
        self.status = status
        self.isUnread = isUnread
    }
}

/// Counts and order for the menu bar and "Next Waiting Agent".
public struct AgentOverview: Equatable, Sendable {
    public struct Counter: Equatable, Sendable {
        public let status: AgentStatus
        public let count: Int
        public let spokenText: String
    }

    /// Needs you, then unread results, then working, then the rest. Longest in its status first.
    public let rows: [AgentSummary]
    private let waiting: [AgentSummary]
    private let unread: [AgentSummary]

    /// `summaries` must be sorted: longest in its status first.
    public init(_ summaries: [AgentSummary]) {
        waiting = summaries.filter(\.status.isWaitingOrAsking)
        unread = summaries.filter { !$0.status.isWaitingOrAsking && $0.isUnread }
        let working = summaries.filter { $0.status == .working }
        let quiet = summaries.filter { !$0.status.isWaitingOrAsking && !$0.isUnread && $0.status != .working }
        rows = waiting + unread + working + quiet
    }

    /// How many agents need the user. The menu bar and the Dock both show it.
    public var waitingCount: Int { waiting.count }
    public var workingCount: Int { count(.working, in: rows) }

    private func count(_ status: AgentStatus, in list: [AgentSummary]) -> Int {
        list.filter { $0.status == status }.count
    }

    /// Only counters above zero.
    public var counters: [Counter] {
        let failed = count(.failed, in: unread), done = count(.done, in: unread), working = workingCount
        return [
            Counter(status: .waitingPermission, count: waitingCount,
                    spokenText: waitingCount == 1 ? "1 needs you" : "\(waitingCount) need you"),
            Counter(status: .failed, count: failed, spokenText: "\(failed) failed"),
            Counter(status: .done, count: done, spokenText: "\(done) done"),
            Counter(status: .working, count: working, spokenText: "\(working) working"),
        ].filter { $0.count > 0 }
    }

    /// The pane after the focused one, going round. Results come only when nobody waits.
    public func next(after focused: PaneID) -> PaneID? {
        let list = (waiting.isEmpty ? unread : waiting).map(\.pane)
        guard let index = list.firstIndex(of: focused) else { return list.first }
        return list[(index + 1) % list.count]
    }
}
