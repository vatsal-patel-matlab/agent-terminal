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

    /// Only counters above zero.
    public var counters: [Counter] {
        func count(_ status: AgentStatus, in list: [AgentSummary]) -> Int {
            list.filter { $0.status == status }.count
        }
        let failed = count(.failed, in: unread), done = count(.done, in: unread), working = count(.working, in: rows)
        return [
            Counter(status: .waitingPermission, count: waiting.count,
                    spokenText: waiting.count == 1 ? "1 needs you" : "\(waiting.count) need you"),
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
