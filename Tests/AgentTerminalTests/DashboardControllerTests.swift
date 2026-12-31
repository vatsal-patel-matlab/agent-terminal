import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

/// A dashboard without a window, and with its task file in a temporary folder.
@MainActor
private final class Practice {
    let store = AgentStore()
    let workspace: WorkspaceController
    let requests: RequestController
    let dashboard: DashboardController
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-dashboard-\(UUID().uuidString)")

    init() {
        workspace = WorkspaceController(store: store, socketPath: nil)
        requests = RequestController(store: store, isOnScreen: { _ in false })
        dashboard = DashboardController(
            workspace: workspace, requests: requests, taskPath: folder.appendingPathComponent(TaskFile.fileName)
        )
        workspace.dashboard = dashboard
        workspace.dashboardVisible = true
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func addAgent() throws -> PaneID {
        let pane = PaneID()
        store.add(pane: pane)
        try send("UserPromptSubmit", to: pane)
        return pane
    }

    func send(_ name: String, to pane: PaneID, _ fields: [String: Any] = [:]) throws {
        let body = try JSONSerialization.data(
            withJSONObject: ["session_id": pane.rawValue.uuidString, "hook_event_name": name].merging(fields) { $1 }
        )
        let event = requests.handle(
            paneIDText: pane.rawValue.uuidString, body: body, canAnswer: true, reply: HookReply { _ in }
        )
        dashboard.handle(pane: pane, event: try #require(event))
    }

    func askPermission(_ command: String, in pane: PaneID) throws {
        try send("PermissionRequest", to: pane, ["tool_name": "Bash", "tool_input": ["command": command]])
    }

    func row(_ pane: PaneID) -> DashboardRow? {
        dashboard.model.rows.first { $0.pane == pane.rawValue }
    }
}

@MainActor
@Test func allowWorksMoreThanOnce() async throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    try practice.askPermission("npm test", in: pane)
    practice.dashboard.allow()
    #expect(practice.requests.requests.isEmpty)
    #expect(practice.dashboard.model.allowLocked)
    try await Task.sleep(for: .milliseconds(800))
    #expect(!practice.dashboard.model.allowLocked)
    try practice.askPermission("npm run build", in: pane)
    practice.dashboard.allow()
    #expect(practice.requests.requests.isEmpty)
}

@MainActor
@Test func listStaysFreshUnderThePointer() throws {
    let practice = Practice()
    let first = try practice.addAgent(), second = try practice.addAgent()
    let order = practice.dashboard.model.rows.map(\.id)
    practice.dashboard.model.pointerOverList = true
    try practice.askPermission("npm test", in: second)
    #expect(practice.row(second)?.mark == .status(.waitingPermission))
    #expect(practice.dashboard.model.summary.needsYouCount == 1)
    #expect(practice.dashboard.model.rows.map(\.id) == order)

    // The side panel and its buttons belong to the selected row.
    practice.dashboard.selectedID = second.rawValue.uuidString
    practice.dashboard.reload()
    #expect(practice.dashboard.model.selectedRow?.pane == second.rawValue)
    #expect(practice.dashboard.model.detail?.request?.pane == second)

    practice.dashboard.model.pointerOverList = false
    practice.dashboard.reload()
    #expect(practice.dashboard.model.rows.first?.pane == second.rawValue)
    #expect(practice.row(first) != nil)
}

@MainActor
@Test func quietIsNoticedWithoutAnEvent() throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    var notes: [String] = []
    practice.dashboard.onHealthNote = { notes.append($1) }
    practice.dashboard.checkHealth(now: Date() + HealthRule.quietAfter - 10, looking: false)
    #expect(notes.isEmpty)
    practice.dashboard.checkHealth(now: Date() + HealthRule.quietAfter + 60, looking: true)
    #expect(notes.isEmpty)
    practice.dashboard.checkHealth(now: Date() + HealthRule.quietAfter + 60, looking: false)
    practice.dashboard.checkHealth(now: Date() + HealthRule.quietAfter + 70, looking: false)
    #expect(notes == ["Quiet for 6 minutes"])

    // Waiting for the user is not the command's time.
    try practice.send("PreToolUse", to: pane, ["tool_name": "Bash", "tool_use_id": "1", "tool_input": ["command": "make"]])
    try practice.askPermission("make", in: pane)
    let answered = Date() + 900
    practice.dashboard.checkHealth(now: answered, looking: false)
    practice.dashboard.reload()
    practice.dashboard.allow()
    practice.dashboard.checkHealth(now: answered + HealthRule.commandAfter - 10, looking: false)
    #expect(notes.count == 1)
    practice.dashboard.checkHealth(now: answered + HealthRule.commandAfter + 10, looking: false)
    #expect(notes.last == "`make` has run for 5 minutes")
}

@MainActor
@Test func noPaneIsOnScreenWhileOpen() {
    let practice = Practice()
    let pane = practice.workspace.model.focusedPane
    practice.workspace.dashboardVisible = false
    #expect(practice.workspace.isInFront(pane))
    practice.workspace.dashboardVisible = true
    #expect(!practice.workspace.isInFront(pane))
}

@MainActor
@Test func denyStartsWithAnEmptyReason() throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    practice.dashboard.beginDeny()
    #expect(!practice.dashboard.model.denying)
    try practice.askPermission("npm test", in: pane)
    practice.dashboard.model.denyReason = "an old reason"
    practice.dashboard.beginDeny()
    #expect(practice.dashboard.model.denying)
    #expect(practice.dashboard.model.denyReason.isEmpty)
}

@MainActor
@Test func mergingMarksOnlyItsOwnTask() {
    let practice = Practice()
    let other = AgentTask(text: "Other", projectFolder: "/tmp/shop", name: "other")
    let closed = AgentTask(text: "Closed", projectFolder: "/tmp/shop", name: "closed", state: .stopped)
    practice.dashboard.tasks = TaskList(tasks: [other, closed])
    practice.dashboard.tasks.continueAfterRestart = false
    practice.workspace.markMerged(worktree: closed.worktreePath)
    #expect(practice.dashboard.tasks.task(closed.id)?.state == .merged)
    #expect(practice.dashboard.tasks.task(other.id)?.state == .waiting)
    practice.workspace.markMerged(worktree: "/tmp/elsewhere")
    #expect(practice.dashboard.tasks.task(other.id)?.state == .waiting)
}

@MainActor
@Test func theAgentPageShowsTheConversation() throws {
    let practice = Practice()
    let pane = PaneID()
    practice.store.add(pane: pane)
    try practice.send("UserPromptSubmit", to: pane, ["prompt": "Build the backend"])
    try practice.send("PostToolUse", to: pane, ["tool_name": "Bash", "tool_use_id": "1", "tool_input": ["command": "npm test"]])
    try practice.send("Stop", to: pane, ["last_assistant_message": "It runs on port 3000."])
    let detail = try #require(practice.dashboard.model.detail)
    #expect(detail.turns.map(\.prompt) == ["Build the backend"])
    #expect(detail.turns.map(\.reply) == ["It runs on port 3000."])
    #expect(detail.turns[0].bars == [.run])
    #expect(detail.delivery == .now)
}

@MainActor
@Test func aMessageToABusyAgentWaitsInItsQueue() throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    let id = pane.rawValue.uuidString
    practice.dashboard.model.drafts[id] = "Now add a login"
    practice.dashboard.sendMessage()
    #expect(practice.workspace.queue.queue(of: pane).items.map(\.text) == ["Now add a login"])
    #expect(practice.dashboard.model.detail?.queue.map(\.text) == ["Now add a login"])
    #expect(practice.dashboard.model.drafts[id] == nil)

    // A refused message stays in the field, with the reason.
    practice.dashboard.model.drafts[id] = "/clear"
    practice.dashboard.sendMessage()
    #expect(practice.dashboard.model.drafts[id] == "/clear")
    #expect(practice.dashboard.model.messageProblem == QueueText.message(for: .slash))
}

@MainActor
@Test func noMessageAfterAnError() throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    try practice.send("StopFailure", to: pane, ["error": "rate_limit"])
    practice.dashboard.model.drafts[pane.rawValue.uuidString] = "go on"
    practice.dashboard.sendMessage()
    #expect(practice.workspace.queue.queue(of: pane).items.isEmpty)
    #expect(practice.dashboard.model.detail?.delivery == .openTheTab)
}

@MainActor
@Test func writingAReasonNeverAllows() throws {
    let practice = Practice()
    let pane = try practice.addAgent()
    try practice.askPermission("rm -rf build", in: pane)
    practice.dashboard.beginDeny()
    practice.dashboard.allow()
    #expect(practice.requests.requests.count == 1)
}
