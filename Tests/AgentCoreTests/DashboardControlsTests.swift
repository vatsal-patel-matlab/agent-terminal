import AgentCore
import Testing

@Test func buttonsForEveryState() {
    let working = DashboardControls.agent(isStarting: false)
    #expect(working.shown == [.tryIt, .openTab, .stop])
    #expect(working.more == [.handOff])
    #expect(DashboardControls.agent(isStarting: false, canMove: true).more.first == .moveToCopy)
    #expect(!working.more.contains(.moveToCopy))
    // Nothing to try or to hand off before Claude runs.
    #expect(DashboardControls.agent(isStarting: true).shown == [.openTab, .stop])
    #expect(DashboardControls.agent(isStarting: true).more.isEmpty)
    #expect(DashboardControls.worktree(hasTab: false).shown == [.reopen])
    #expect(DashboardControls.worktree(hasTab: true).shown == [.reopen, .openTab])
    #expect(DashboardControls.worktree(hasTab: false).more == [.removeWorktree])
    #expect(DashboardControls.task(isStopped: false, canReopen: false).shown == [.startNow, .edit, .remove])
    #expect(DashboardControls.task(isStopped: true, canReopen: true).shown == [.reopen, .remove])
    #expect(DashboardControls.task(isStopped: true, canReopen: false).shown == [.startNow, .remove])
}

@Test func messageDeliveryForEveryStatus() {
    for status: AgentStatus in [.ready, .done] { #expect(MessageDelivery(status: status) == .now) }
    for status: AgentStatus in [.working, .waitingPermission, .askingQuestion] {
        #expect(MessageDelivery(status: status) == .afterThisTurn)
    }
    #expect(MessageDelivery(status: .failed) == .openTheTab)
    #expect(MessageDelivery(status: .noAgent) == nil)
}
