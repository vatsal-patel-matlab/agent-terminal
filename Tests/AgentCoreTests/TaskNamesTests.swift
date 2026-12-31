import AgentCore
import Foundation
import Testing

@Test func takenNamesGetANumber() {
    #expect(WorktreeName.unused("handoff-a", taken: []) == "handoff-a")
    #expect(WorktreeName.unused("handoff-a", taken: ["handoff-a", "handoff-a-2"]) == "handoff-a-3")
    let long = String(repeating: "a", count: WorktreeName.maxLength)
    #expect(WorktreeName.isAllowed(WorktreeName.unused(long, taken: [long])))
}

@Test func sameProjectNamesAreToldApart() {
    #expect(ProjectName.shown("/a/shop", among: ["/a/shop", "/a/blog"]) == "shop")
    #expect(ProjectName.shown("/a/shop", among: ["/a/shop", "/b/shop"]) == "a/shop")
}

@MainActor
@Test func statusTimeStartsWithTheStatus() throws {
    var now = Date(timeIntervalSince1970: 100)
    let store = AgentStore(now: { now })
    let pane = PaneID()
    store.add(pane: pane)
    func send(_ name: String) throws {
        let body = try JSONSerialization.data(withJSONObject: ["session_id": "s", "hook_event_name": name, "tool_name": "Read"])
        store.handleHook(paneIDText: pane.rawValue.uuidString, body: body)
    }
    try send("UserPromptSubmit")
    now += 60
    try send("PostToolUse")
    #expect(store.statusSince(of: pane) == Date(timeIntervalSince1970: 100))
    try send("Stop")
    #expect(store.statusSince(of: pane) == now)
}

@Test func aTabInTheBackgroundKeepsTheFocus() {
    var model = WorkspaceModel()
    let first = model.focusedPane, second = PaneID()
    model.addTab(second, focused: false)
    #expect(model.focusedPane == first)
    #expect(model.tabs == [first, second])
}

@Test func stoppedTasksHaveTheirOwnSection() {
    let waiting = DashboardTask(id: UUID(), name: "later", project: "shop", goal: nil, text: "", waitLine: "")
    let stopped = DashboardTask(id: UUID(), name: "old", project: "shop", goal: nil, text: "", waitLine: "", isStopped: true)
    let sections = DashboardModel(agents: [], tasks: [waiting, stopped]).sections
    #expect(sections.map(\.title) == ["Waiting to start", "Stopped"])
    #expect(sections.map(\.rows.count) == [1, 1])
}
