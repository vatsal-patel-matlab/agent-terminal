import AgentCore
import Testing

@Test func buttonsForEveryState() {
    let working = DashboardControls.agent(isFinished: false, inGit: true, hasOwnBranch: true)
    #expect(working.shown == [.openTab, .tryIt, .review])
    #expect(working.more == [.handOff, .stop])
    #expect(DashboardControls.agent(isFinished: true, inGit: true, hasOwnBranch: true).shown == [.openTab, .tryIt, .review, .merge])
    #expect(DashboardControls.agent(isFinished: true, inGit: true, hasOwnBranch: false).shown == [.openTab, .tryIt, .review])
    #expect(DashboardControls.agent(isFinished: true, inGit: false, hasOwnBranch: false).shown == [.openTab, .tryIt])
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
