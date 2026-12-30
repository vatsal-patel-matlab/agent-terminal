import AgentCore
import Testing

@Test(arguments: [
    (AgentStatus.waitingPermission, AlertDecision.show(.needsYou)), (.askingQuestion, .show(.needsYou)),
    (.failed, .show(.needsYou)), (.done, .show(.finished)), (.working, .remove), (.ready, .remove), (.noAgent, .remove),
])
func everyAlertRow(status: AgentStatus, expected: AlertDecision) {
    let from: AgentStatus = status == .working ? .ready : .working
    let change = StatusChange(pane: PaneID(), from: from, to: status)
    #expect(AlertRule.decide(change, isOnScreen: false) == expected)
    #expect(AlertRule.decide(change, isOnScreen: true) == .remove)
}

@Test func aSeenFailureRemovesTheAlert() {
    let change = StatusChange(pane: PaneID(), from: .failed, to: .failed)
    #expect(AlertRule.decide(change, isOnScreen: false) == .remove)
}
