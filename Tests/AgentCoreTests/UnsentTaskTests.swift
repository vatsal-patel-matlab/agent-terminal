import Testing
@testable import AgentCore

private let waiting = AgentTask(text: "old", projectFolder: "/p", name: "old")

@Test func unsentTextComesBackUntilTheTaskStarts() {
    var unsent = UnsentTask()
    #expect(unsent.text(editing: nil).isEmpty)
    unsent.keep("fix the login", editing: nil)
    #expect(unsent.text(editing: nil) == "fix the login")
    unsent.started()
    #expect(unsent.text(editing: nil).isEmpty)
}

@Test func editingATaskNeitherUsesNorChangesTheUnsentText() {
    var unsent = UnsentTask()
    unsent.keep("new idea", editing: nil)
    #expect(unsent.text(editing: waiting) == "old")
    unsent.keep("old, changed", editing: waiting)
    #expect(unsent.text(editing: nil) == "new idea")
}

@Test func deletingAllTheTextForgetsIt() {
    var unsent = UnsentTask()
    unsent.keep("something", editing: nil)
    unsent.keep("", editing: nil)
    #expect(unsent.text(editing: nil).isEmpty)
}
