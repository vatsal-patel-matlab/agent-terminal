import AgentCore
import Foundation
import Testing

@Test func nameFromTask() {
    #expect(WorktreeName.fromTask("Add a login page") == "add-a-login-page")
    #expect(WorktreeName.fromTask("Café crème") == "cafe-creme")
    #expect(WorktreeName.fromTask("!!!") == "task")
    #expect(WorktreeName.fromTask("") == "task")
    #expect(WorktreeName.fromTask("123abc") == "abc")
    let long = String(repeating: "a", count: 80)
    #expect(WorktreeName.fromTask(long).count == WorktreeName.maxLength)
}

@Test func nameNeverNeedsQuoting() {
    let name = WorktreeName.fromTask("Add a login page with email")
    #expect(WorktreeName.isAllowed(name))
    #expect(name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" })
}

@Test func existingBranchIsRefused() {
    let reason = WorktreeName.refusal(
        name: "login-page", existingFolders: [], existingBranches: ["worktree-login-page"]
    )
    #expect(reason != nil)
    #expect(WorktreeName.refusal(name: "login-page", existingFolders: ["login-page"], existingBranches: []) != nil)
    #expect(WorktreeName.refusal(name: "login-page", existingFolders: [], existingBranches: []) == nil)
}

@Test func everyWorktreeState() {
    #expect(WorktreeStateRule.state(
        gitError: true, folderMissing: false, agent: .ready, conflict: false, dirty: false, commitsAhead: 1
    ) == .unknown)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .working, conflict: false, dirty: false, commitsAhead: 1
    ) == .working)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .waitingPermission, conflict: false, dirty: false, commitsAhead: 1
    ) == .needsYou)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .ready, conflict: true, dirty: false, commitsAhead: 1
    ) == .conflict)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .ready, conflict: false, dirty: true, commitsAhead: 1
    ) == .notCommitted)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .ready, conflict: false, dirty: false, commitsAhead: 2
    ) == .ready)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .noAgent, conflict: false, dirty: false, commitsAhead: 0
    ) == .nothingToMerge)
    #expect(WorktreeStateRule.state(
        gitError: false, folderMissing: false, agent: .ready, conflict: nil, dirty: false, commitsAhead: 1
    ) == .unknown)
}

@Test func removalListsIgnoredFiles() {
    let check = RemovalRule.check(
        inUse: false, dirty: false, locked: false, ignoredFiles: [".env", "node_modules/"], unmergedCommits: false
    )
    #expect(check.allowed)
    #expect(check.ignoredFiles == [".env", "node_modules/"])
    #expect(check.reason?.contains(".env") == true)
}

@Test func removalIsBlockedWhileInUse() {
    let check = RemovalRule.check(
        inUse: true, dirty: false, locked: false, ignoredFiles: [], unmergedCommits: false
    )
    #expect(check.allowed == false)
    #expect(check.reason != nil)
}

@Test func unmergedBranchStays() {
    let check = RemovalRule.check(
        inUse: false, dirty: false, locked: false, ignoredFiles: [], unmergedCommits: true
    )
    #expect(check.allowed)
    #expect(check.keepsBranch)
}

@Test func twoAgentsInOneFolder() {
    let a = PaneID()
    let b = PaneID()
    let warnings = OverlapRule.warnings(places: [
        place(a, title: "Tab 1", worktree: "/repo", repo: "/repo/.git", running: true, files: []),
        place(b, title: "Tab 3", worktree: "/repo", repo: "/repo/.git", running: true, files: []),
    ])
    #expect(warnings.contains { $0.kind == .sameFolder && $0.pane == a && $0.text == "Shared with Tab 3" })
    #expect(warnings.contains { $0.kind == .sameFolder && $0.pane == b && $0.text == "Shared with Tab 1" })
}

@Test func twoShellsAreFine() {
    let warnings = OverlapRule.warnings(places: [
        place(PaneID(), title: "Tab 1", worktree: "/repo", repo: "/repo/.git", running: false, files: []),
        place(PaneID(), title: "Tab 2", worktree: "/repo", repo: "/repo/.git", running: false, files: []),
    ])
    #expect(warnings.isEmpty)
}

@Test func sameFileInTwoWorktrees() {
    let a = PaneID()
    let warnings = OverlapRule.warnings(places: [
        place(a, title: "login-page", worktree: "/repo/.claude/worktrees/login-page", repo: "/repo/.git", running: true, files: ["Header.ts"]),
        place(PaneID(), title: "api-cache", worktree: "/repo/.claude/worktrees/api-cache", repo: "/repo/.git", running: true, files: ["Header.ts"]),
    ])
    #expect(warnings.contains { $0.kind == .sameFile && $0.pane == a && $0.file == "Header.ts" })
}

@Test func otherRepositoryIsIgnored() {
    let warnings = OverlapRule.warnings(places: [
        place(PaneID(), title: "a", worktree: "/one", repo: "/one/.git", running: true, files: ["a.swift"]),
        place(PaneID(), title: "b", worktree: "/two", repo: "/two/.git", running: true, files: ["a.swift"]),
    ])
    #expect(warnings.filter { $0.kind == .sameFile }.isEmpty)
}

@Test func renamedFileCounts() {
    let status = GitStatus.parse(nulStatus())
    #expect(status.changedFiles.contains("old.txt"))
    #expect(status.changedFiles.contains("new.txt"))
}

@Test func unknownBlocksMerge() {
    let input = MergeInput(
        agentWorkingInWorktree: false, agentWorkingInMain: false, worktreeClean: nil,
        conflict: false, conflictFiles: [], mainHasBranch: true, mainClean: true,
        mergeInProgress: false, testsPassedForThisCommit: true, mainHasNewerCommits: 0,
        shownCommit: "abc", worktreeCommit: "abc"
    )
    #expect(MergeRule.canMerge(MergeRule.checks(input)) == false)
}

@Test func testsDoNotBlockMerge() {
    let input = MergeInput(
        agentWorkingInWorktree: false, agentWorkingInMain: false, worktreeClean: true,
        conflict: false, conflictFiles: [], mainHasBranch: true, mainClean: true,
        mergeInProgress: false, testsPassedForThisCommit: false, mainHasNewerCommits: 0,
        shownCommit: "abc", worktreeCommit: "abc"
    )
    let checks = MergeRule.checks(input)
    #expect(MergeRule.canMerge(checks))
    #expect(MergeRule.buttonTitle(testsPassed: false) == "Merge without tests")
    #expect(checks.contains { $0.title == "Tests" && $0.verdict == .warn })
}

@Test func movedBranchIsRefused() {
    let input = MergeInput(
        agentWorkingInWorktree: false, agentWorkingInMain: false, worktreeClean: true,
        conflict: false, conflictFiles: [], mainHasBranch: true, mainClean: true,
        mergeInProgress: false, testsPassedForThisCommit: true, mainHasNewerCommits: 0,
        shownCommit: "aaa", worktreeCommit: "bbb"
    )
    #expect(MergeRule.canMerge(MergeRule.checks(input)) == false)
}

@Test func worktreeListReadsMainFirst() {
    var data = Data()
    for line in [
        "worktree /repo",
        "HEAD abc",
        "branch refs/heads/main",
        "",
        "worktree /repo/.claude/worktrees/login-page",
        "HEAD def",
        "branch refs/heads/worktree-login-page",
        "locked",
        "",
    ] {
        data.append(contentsOf: line.utf8)
        data.append(0)
    }
    let list = WorktreeList.parse(data)
    #expect(list?.count == 2)
    #expect(list?.first?.isMain == true)
    #expect(list?.first?.branch == "main")
    #expect(list?.last?.isLocked == true)
    #expect(list?.last?.branch == "worktree-login-page")
}

@Test func hookReadsWorkingDirectory() throws {
    let data = try JSONSerialization.data(withJSONObject: [
        "session_id": "abc123",
        "hook_event_name": "SessionStart",
        "cwd": "/tmp/worktree",
    ])
    let event = try #require(HookEvent.parse(data))
    #expect(event.workingDirectory == "/tmp/worktree")
}

@Test func emptyOrWrongCwdIsIgnored() throws {
    let empty = try JSONSerialization.data(withJSONObject: [
        "session_id": "abc123", "hook_event_name": "Stop", "cwd": "",
    ])
    #expect(HookEvent.parse(empty)?.workingDirectory == nil)
    let wrong = try JSONSerialization.data(withJSONObject: [
        "session_id": "abc123", "hook_event_name": "Stop", "cwd": 12,
    ])
    #expect(HookEvent.parse(wrong)?.workingDirectory == nil)
}

@Test func subagentFolderIsIgnored() {
    let event = HookEvent(
        sessionID: "s", agentID: "sub", kind: .postToolUse, workingDirectory: "/tmp/other"
    )
    #expect(PaneFolderRule.cwd(from: event) == nil)
}

@Test func gitBarHidesZeroCounts() {
    let status = GitStatus(
        kind: .ready, branch: "worktree-login-page", commit: "abcdef1234",
        changedCount: 3, newCount: 0, conflictedFiles: [], changedFiles: ["a"],
        renamedFrom: [:], isClean: false
    )
    let line = GitBarText.line(status: status, commitsAhead: 2, sharedWith: nil)
    #expect(line.contains("login-page"))
    #expect(line.contains("3 changed"))
    #expect(line.contains("2 commits"))
    #expect(line.contains("new") == false)
}

private func place(
    _ pane: PaneID, title: String, worktree: String, repo: String, running: Bool, files: [String]
) -> PaneGitPlace {
    PaneGitPlace(
        pane: pane, tabTitle: title, worktreePath: worktree, repositoryPath: repo,
        agentRunning: running, changedFiles: files
    )
}

private func nulStatus() -> Data {
    var data = Data()
    for record in [
        "# branch.oid abcdef1234567890",
        "# branch.head main",
        "2 R. N... 100644 100644 100644 aaa bbb R100 new.txt",
        "old.txt",
    ] {
        data.append(contentsOf: record.utf8)
        data.append(0)
    }
    return data
}
