import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// The Agents page over a real repository, without shells and without a window.
@MainActor
final class PracticePage: GitPaneSource {
    let repo: PracticeRepository
    let home: PracticeHome
    let store = AgentStore()
    let workspace: WorkspaceController
    let requests: RequestController
    let dashboard: DashboardController
    private var folders: [PaneID: String] = [:]
    private let taskFolder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-page-\(UUID().uuidString)")

    init() async throws {
        repo = try await PracticeRepository()
        home = try PracticeHome()
        workspace = WorkspaceController(store: store, socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings)
        requests = RequestController(store: store, isOnScreen: { _ in false })
        dashboard = DashboardController(
            workspace: workspace, requests: requests, taskPath: taskFolder.appendingPathComponent(TaskFile.fileName)
        )
        workspace.dashboard = dashboard
        workspace.dashboardVisible = true
        let monitor = RepositoryMonitor(runner: .shared, store: store, panes: self)
        workspace.gitMonitor = monitor
        monitor.onChange = { [weak dashboard] in dashboard?.reload() }
    }

    deinit { try? FileManager.default.removeItem(at: taskFolder) }

    func shellDirectory(for pane: PaneID) -> String? { folders[pane] }
    func tabTitle(for pane: PaneID) -> String { workspace.model.title(of: pane) }
    func isOpen(_ pane: PaneID) -> Bool { folders[pane] != nil }

    /// An agent at work in this folder.
    func addAgent(_ name: String, in folder: String, prompt: String = "Do it") async throws -> PaneID {
        let pane = PaneID()
        folders[pane] = folder
        workspace.model.addTab(pane, focused: false)
        workspace.model.rename(pane, to: name)
        store.add(pane: pane)
        try send("UserPromptSubmit", to: pane, ["prompt": prompt, "cwd": folder])
        try await until { workspace.gitMonitor?.snapshot(for: pane)?.worktreePath == folder }
        return pane
    }

    func send(_ name: String, to pane: PaneID, _ fields: [String: Any] = [:]) throws {
        let body = try JSONSerialization.data(
            withJSONObject: ["session_id": pane.rawValue.uuidString, "hook_event_name": name].merging(fields) { $1 }
        )
        let event = requests.handle(
            paneIDText: pane.rawValue.uuidString, body: body, canAnswer: true, reply: HookReply { _ in }
        )
        let accepted = try #require(event)
        workspace.gitHook(pane: pane, event: accepted)
        dashboard.handle(pane: pane, event: accepted)
    }

    func close(_ pane: PaneID) {
        folders[pane] = nil
        dashboard.paneClosed(pane)
        store.remove(pane: pane)
        dashboard.reload()
        workspace.gitMonitor?.paneClosed(pane)
    }

    func until(_ isTrue: () -> Bool) async throws {
        for _ in 0 ..< 400 where !isTrue() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(isTrue())
    }
}

@MainActor
@Test func changesAndMergingStayOnTheAgentsPage() async throws {
    let page = try await PracticePage()
    let tree = try await page.repo.addWorktree("login")
    try page.repo.write("a.txt", "new\n", in: tree)
    try await page.repo.commit("work", in: tree)
    let pane = try await page.addAgent("login", in: tree)
    try page.send("Stop", to: pane, ["last_assistant_message": "Done"])
    page.dashboard.select(pane.rawValue.uuidString)
    try await page.until { page.dashboard.model.detail?.worktree?.step.action == .merge }

    page.dashboard.show(page: .changes)
    #expect(page.dashboard.model.shownPage == .changes)
    #expect(page.workspace.review.worktree == tree)
    #expect(page.workspace.review.panel.superview === page.dashboard.reviewBox)
    page.dashboard.takeNextStep()
    #expect(page.workspace.dashboardVisible)

    // The shortcut of the Git panel shows the same page here, and goes back.
    page.workspace.toggleGitPanel()
    #expect(page.dashboard.model.shownPage == .conversation)
    page.workspace.toggleGitPanel()
    #expect(page.dashboard.model.shownPage == .changes)
    #expect(page.workspace.dashboardVisible)
    #expect(!page.workspace.gitPanelVisible)
}

@MainActor
@Test func nothingIsAnsweredFromTheChangesPage() async throws {
    let page = try await PracticePage()
    let pane = try await page.addAgent("main", in: page.repo.main)
    try await page.until { page.dashboard.model.detail?.worktree != nil }
    page.dashboard.show(page: .changes)
    try page.send("PermissionRequest", to: pane, ["tool_name": "Bash", "tool_input": ["command": "rm -rf build"]])
    // The command is not on screen here.
    page.dashboard.allow()
    page.dashboard.beginDeny()
    #expect(page.requests.requests.count == 1)
    #expect(!page.dashboard.model.denying)
    page.dashboard.show(page: .conversation)
    page.dashboard.allow()
    #expect(page.requests.requests.isEmpty)
}

@MainActor
@Test func theChoiceFollowsTheWorkOfAClosedAgent() async throws {
    let page = try await PracticePage()
    let one = try await page.repo.addWorktree("one"), two = try await page.repo.addWorktree("two")
    _ = try await page.addAgent("main", in: page.repo.main)
    let pane = try await page.addAgent("one", in: one)
    page.dashboard.select(pane.rawValue.uuidString)
    try await page.until { page.dashboard.model.rows.contains { $0.worktree == two && $0.pane == nil } }
    #expect(!page.dashboard.model.rows.contains { $0.id == one })

    page.close(pane)
    #expect(page.dashboard.model.selectedRow?.id == one)
    // Without an agent there is no conversation, so its changes are shown.
    #expect(page.dashboard.model.shownPage == .changes)
    #expect(page.dashboard.model.detail?.controls == .worktree(hasTab: false))
}

@MainActor
@Test func aStartingAgentIsShownUntilItReports() async throws {
    let page = try await PracticePage()
    let pane = PaneID()
    page.store.add(pane: pane)
    page.workspace.startingAgents[pane] = StartingAgent(worktree: nil)
    page.dashboard.select(pane.rawValue.uuidString)
    #expect(page.dashboard.model.selectedRow?.mark == .starting)
    try page.send("SessionStart", to: pane)
    #expect(page.workspace.startingAgents.isEmpty)
    #expect(page.dashboard.model.selectedRow?.mark == .status(.ready))
}

@MainActor
@Test func aRequestThatReplacesAnotherCannotBeAllowedAtOnce() async throws {
    let page = try await PracticePage()
    let first = try await page.addAgent("first", in: page.repo.main)
    let second = try await page.addAgent("second", in: page.repo.main)
    page.dashboard.select(first.rawValue.uuidString)
    func ask(_ pane: PaneID) throws {
        try page.send("PermissionRequest", to: pane, ["tool_name": "Bash", "tool_input": ["command": "rm -rf build"]])
    }
    try ask(first)
    try ask(second)
    // The tab closes, and the page shows the other agent by itself.
    page.requests.release([first])
    page.close(first)
    #expect(page.dashboard.model.selectedRow?.pane == second.rawValue)
    page.dashboard.allow()
    #expect(page.requests.requests.count == 1)
    #expect(page.dashboard.model.allowLocked)
    try await Task.sleep(for: .milliseconds(700))
    page.dashboard.allow()
    #expect(page.requests.requests.isEmpty)
}

@MainActor
@Test func aFailedStartIsForgotten() async throws {
    let page = try await PracticePage()
    let pane = PaneID()
    page.store.add(pane: pane)
    page.workspace.startingAgents[pane] = StartingAgent(worktree: "/w", typedAt: Date() - 60)
    page.workspace.dropFailedStarts()
    #expect(page.workspace.startingAgents.isEmpty)
    // Until the command is typed, a slow shell is no failure.
    page.workspace.startingAgents[pane] = StartingAgent(worktree: "/w")
    page.workspace.dropFailedStarts()
    #expect(page.workspace.isStartingClaude(in: "/w"))
    #expect(!page.workspace.mayStartClaude(in: "/w"))
}

@MainActor
@Test func anAgentInASubmoduleHasChanges() async throws {
    let page = try await PracticePage(), other = try await PracticeRepository()
    try await page.repo.git("-c", "protocol.file.allow=always", "submodule", "add", "-q", other.main, "sub")
    let sub = page.repo.main + "/sub"
    let pane = try await page.addAgent("sub", in: sub)
    page.dashboard.select(pane.rawValue.uuidString)
    try await page.until { page.dashboard.model.detail?.worktree?.id == sub }
}

@MainActor
@Test func aWorktreeIsMadeOnlyWhenAsked() async throws {
    let page = try await PracticePage()
    func command(_ usesWorktree: Bool, _ folder: String) -> (folder: String, command: String) {
        page.workspace.startPlace(of: AgentTask(text: "x", projectFolder: folder, usesWorktree: usesWorktree, name: "one"))
    }
    let main = page.repo.main
    #expect(command(false, main) == (main, "claude"))
    let own = command(true, main)
    #expect(own.folder == main && own.command.hasPrefix("claude --worktree one"))
}

@MainActor
@Test func workInTheMainFolderCanBeCommitted() async throws {
    let page = try await PracticePage()
    let pane = try await page.addAgent("main", in: page.repo.main)
    page.dashboard.select(pane.rawValue.uuidString)
    try page.repo.write("a.txt", "changed\n")
    try page.send("Stop", to: pane)
    try await page.until { page.dashboard.model.detail?.worktree?.step.action == .commit }
    try await page.repo.commit("work")
    try page.send("Stop", to: pane)
    try await page.until { page.dashboard.model.detail?.worktree?.step.action == nil }
}

@MainActor
@Test func aStoppedTaskIsShownBeforeItsNeighbour() async throws {
    let page = try await PracticePage()
    _ = try await page.addAgent("other", in: page.repo.main)
    let pane = try await page.addAgent("mine", in: page.repo.main)
    let task = AgentTask(text: "x", projectFolder: page.repo.main, usesWorktree: false, name: "mine", state: .running, pane: pane)
    page.dashboard.tasks = TaskList(tasks: [task])
    page.dashboard.reload()
    page.dashboard.select(pane.rawValue.uuidString)
    page.close(pane)
    #expect(page.dashboard.model.selectedRow?.task == task.id)
}
