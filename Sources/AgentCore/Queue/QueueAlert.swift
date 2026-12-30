/// Whether a Done or pause should become an alert. Status is decided first, then the queue.
public enum QueueAlert {
    public static let pausedTitle = "Queue paused"

    public static func holdsDoneAlert(_ queue: PromptQueue) -> Bool {
        !queue.items.isEmpty && (queue.state == .waiting || queue.state == .sending)
    }

    /// Error and question already have their own alert, so the queue does not send a second one.
    public static func showsPausedAlert(reason: String, status: AgentStatus, isOnScreen: Bool) -> Bool {
        guard !isOnScreen else { return false }
        if reason == PromptQueue.stoppedWithError { return false }
        if status == .askingQuestion || status == .waitingPermission { return false }
        return true
    }
}
