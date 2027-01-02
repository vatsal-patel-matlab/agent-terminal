/// The text of a new task that has not started. Only in memory: it is never saved or logged.
public struct UnsentTask: Sendable {
    private var text = ""

    public init() {}

    /// A waiting task that is edited shows its own text, not the unsent one.
    public func text(editing task: AgentTask?) -> String {
        task?.text ?? text
    }

    /// The sheet closed, for any reason. Editing says nothing about the next task.
    public mutating func keep(_ typed: String, editing task: AgentTask?) {
        if task == nil { text = typed }
    }

    /// A new task is in the list now, and has its text.
    public mutating func started() {
        text = ""
    }
}
