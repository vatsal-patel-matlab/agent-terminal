import AgentCore
import Testing

private let a = PaneID(), b = PaneID(), c = PaneID(), other = PaneID()

private func agent(_ pane: PaneID, _ status: AgentStatus, unread: Bool = false) -> AgentSummary {
    AgentSummary(pane: pane, status: status, isUnread: unread)
}

@Test func repeatedPressesVisitEveryWaitingPane() {
    let overview = AgentOverview([
        agent(a, .waitingPermission), agent(other, .done, unread: true), agent(b, .askingQuestion),
        agent(c, .waitingPermission),
    ])
    #expect(overview.next(after: other) == a)
    #expect(overview.next(after: a) == b)
    #expect(overview.next(after: b) == c)
    #expect(overview.next(after: c) == a)
}

@Test func resultsComeOnlyWhenNobodyWaits() {
    let overview = AgentOverview([agent(a, .failed), agent(b, .failed, unread: true), agent(c, .done, unread: true)])
    #expect(overview.next(after: other) == b)
    #expect(overview.next(after: b) == c)
}

@Test func nothingToDoGivesNothing() {
    #expect(AgentOverview([]).next(after: a) == nil)
    #expect(AgentOverview([agent(a, .working), agent(b, .failed), agent(c, .ready)]).next(after: other) == nil)
    #expect(AgentOverview([agent(a, .waitingPermission)]).next(after: a) == a)
}

@Test func countersSkipZeroReadyAndSeenFailures() {
    #expect(AgentOverview([agent(a, .ready), agent(b, .failed)]).counters.isEmpty)
    let all = AgentOverview([
        agent(PaneID(), .working), agent(a, .done, unread: true), agent(b, .failed, unread: true),
        agent(c, .waitingPermission), agent(other, .askingQuestion),
    ]).counters
    #expect(all.map(\.status) == [.waitingPermission, .failed, .done, .working])
    #expect(all.map(\.count) == [2, 1, 1, 1])
}

@Test func rowsAreInMenuOrder() {
    let overview = AgentOverview([
        agent(a, .ready), agent(b, .working), agent(c, .done, unread: true), agent(other, .waitingPermission),
    ])
    #expect(overview.rows.map(\.pane) == [other, c, b, a])
}
