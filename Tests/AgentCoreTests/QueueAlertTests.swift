import AgentCore
import Testing

@Test func doneAlertWaitsWhileTheQueueMaySend() {
    var queue = PromptQueue()
    _ = queue.add("one", claudeReady: false)
    #expect(QueueAlert.holdsDoneAlert(queue))
    queue.pauseByUser()
    #expect(!QueueAlert.holdsDoneAlert(queue))
}

@Test func pausedQueueAlertsUnlessErrorOrQuestionAlreadyDid() {
    #expect(QueueAlert.showsPausedAlert(reason: PromptQueue.stoppedByYou, status: .ready, isOnScreen: false))
    #expect(!QueueAlert.showsPausedAlert(reason: PromptQueue.stoppedByYou, status: .ready, isOnScreen: true))
    #expect(!QueueAlert.showsPausedAlert(reason: PromptQueue.stoppedWithError, status: .failed, isOnScreen: false))
    #expect(!QueueAlert.showsPausedAlert(reason: PromptQueue.pausedByYou, status: .askingQuestion, isOnScreen: false))
    #expect(QueueAlert.showsPausedAlert(reason: PromptQueue.askedSomething, status: .done, isOnScreen: false))
}
