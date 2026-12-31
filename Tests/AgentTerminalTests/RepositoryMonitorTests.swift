import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

@MainActor
private final class Tabs: GitPaneSource {
    var folders: [PaneID: String] = [:]
    func shellDirectory(for pane: PaneID) -> String? { folders[pane] }
    func tabTitle(for pane: PaneID) -> String { "Tab" }
    func isOpen(_ pane: PaneID) -> Bool { folders[pane] != nil }
}

@MainActor
@Test func barFollowsClaudeAndFindsSameFiles() async throws {
    let repo = try await PracticeRepository()
    let one = try await repo.addWorktree("one"), two = try await repo.addWorktree("two")
    try repo.write("a.txt", "1\n", in: one)
    try await repo.commit("work", in: one)
    try repo.write("a.txt", "2\n", in: two)
    let pane = PaneID(), tabs = Tabs(), store = AgentStore()
    tabs.folders[pane] = repo.main
    store.add(pane: pane)
    let monitor = RepositoryMonitor(runner: .shared, store: store, panes: tabs)
    monitor.paneFocused(pane)
    await monitor.refreshNow(pane)
    // Two reads can meet; the later one waits for the first.
    while monitor.focusedWorktrees.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    #expect(monitor.snapshot(for: pane)?.worktreePath == repo.main)
    let rows = monitor.focusedWorktrees
    #expect(rows.map(\.commitsAhead) == [0, 1, 0])
    #expect(rows[1].conflict == false && rows[1].changedFiles == ["a.txt"])
    #expect(monitor.sameFileWarnings(for: one).map(\.text) == ["Also changed in two"])
    #expect(monitor.sameFileWarnings(for: repo.main).isEmpty)

    let body = try JSONSerialization.data(
        withJSONObject: ["session_id": "s", "hook_event_name": "SessionStart", "cwd": one]
    )
    let start = try #require(store.handleHook(paneIDText: pane.rawValue.uuidString, body: body))
    monitor.hookReceived(pane: pane, event: start)
    for _ in 0 ..< 1000 where monitor.snapshot(for: pane)?.worktreePath != one {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(monitor.panes(in: one) == [pane])
    tabs.folders[pane] = nil
    monitor.paneClosed(pane)
    #expect(monitor.panes(in: one).isEmpty)
}
