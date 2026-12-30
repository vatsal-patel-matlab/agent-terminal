import AgentCore
import Testing

@Test func everyNamedStatusHasDistinctText() {
    let statuses: [AgentStatus] = [
        .ready, .working, .waitingPermission, .askingQuestion, .done, .failed,
    ]
    let texts = statuses.compactMap(\.displayText)
    #expect(texts.count == statuses.count)
    #expect(Set(texts).count == texts.count)
    #expect(AgentStatus.noAgent.displayText == nil)
}

@Test func midTurnMatchesTheWaitingStatuses() {
    #expect(AgentStatus.working.isMidTurn)
    #expect(AgentStatus.waitingPermission.isMidTurn)
    #expect(AgentStatus.askingQuestion.isMidTurn)
    #expect(!AgentStatus.noAgent.isMidTurn)
    #expect(!AgentStatus.ready.isMidTurn)
    #expect(!AgentStatus.done.isMidTurn)
    #expect(!AgentStatus.failed.isMidTurn)
}
