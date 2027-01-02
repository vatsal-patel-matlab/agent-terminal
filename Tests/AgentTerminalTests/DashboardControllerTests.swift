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

    init() throws {
        let home = try PracticeHome()
        workspace = WorkspaceController(
            store: store, socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings
        )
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
    let practice = try Practice()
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
    let practice = try Practice()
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
    let practice = try Practice()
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
@Test func noTabIsOnScreenWhileOpen() throws {
    let practice = try Practice()
    let pane = practice.workspace.model.focusedPane
    practice.workspace.dashboardVisible = false
    #expect(practice.workspace.isInFront(pane))
    practice.workspace.dashboardVisible = true
    #expect(!practice.workspace.isInFront(pane))
}

@MainActor
@Test func denyStartsWithAnEmptyReason() throws {
    let practice = try Practice()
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
@Test func mergingMarksOnlyItsOwnTask() throws {
    let practice = try Practice()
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
@Test func theAgentPageBorrowsTheRunningTerminal() throws {
    let practice = try Practice()
    let pane = try practice.addAgent()
    let session = TerminalPaneSession(paneID: pane, startDirectory: "/tmp", socketPath: nil)
    practice.workspace.sessions[pane] = session
    practice.dashboard.reload()
    #expect(session.view.superview === practice.dashboard.terminalBox)
    #expect(practice.workspace.isInFront(pane))

    // A click in it stays on the page.
    practice.workspace.terminalSessionWasClicked(session)
    #expect(practice.workspace.dashboardVisible)

    // Its tab takes it back.
    practice.workspace.model.addTab(pane)
    practice.workspace.dashboardVisible = false
    practice.workspace.refreshUI()
    #expect(session.view.superview === practice.workspace.paneLayout.chrome(of: pane)?.contentView)
}

@MainActor
@Test func writingAReasonNeverAllows() throws {
    let practice = try Practice()
    let pane = try practice.addAgent()
    try practice.askPermission("rm -rf build", in: pane)
    practice.dashboard.beginDeny()
    practice.dashboard.allow()
    #expect(practice.requests.requests.count == 1)
}

/// The start of the app once opened the settings window here, because two names were mixed up.
@MainActor
@Test func startingShowsTheKeysAndOpensNoSettings() throws {
    let home = try PracticeHome()
    let settings = SettingsStore()
    settings.update { $0.shortcuts = ["inbox": "cmd+j"] }
    let store = AgentStore()
    let workspace = WorkspaceController(
        store: store, socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings, settings: settings
    )
    var opened = 0
    workspace.showSettings = { opened += 1 }
    workspace.showShortcuts = { opened += 1 }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-start-\(UUID().uuidString)")
    workspace.attachDashboard(
        requests: RequestController(store: store, isOnScreen: { _ in false }),
        taskPath: folder.appendingPathComponent(TaskFile.fileName)
    )
    #expect(opened == 0)
    #expect(workspace.dashboard?.model.shortcuts.shortcut(for: .inbox) == Shortcut(text: "cmd+j"))
}
