import AgentCore
import AppKit

/// A tab in which Claude was started and has not reported yet.
struct StartingAgent {
    var worktree: String?
    /// Nil until the shell was ready and the command was typed.
    var typedAt: Date?

    /// Claude can wait for an answer in its terminal, such as "Do you trust this folder?".
    var takesLong: Bool { typedAt.map { Date().timeIntervalSince($0) > StartingAgent.normalSeconds } ?? false }

    static let normalSeconds: TimeInterval = 12
}

/// Worktrees: what the lists show about them, and what their buttons do.
extension WorkspaceController {
    /// What Git questions are about: the tab in front, or the choice on the Agents page.
    var gitPane: PaneID {
        dashboardVisible ? dashboard?.gitPane ?? model.focusedPane : model.focusedPane
    }

    func refreshGit() {
        gitMonitor?.paneFocused(gitPane)
        gitMonitor?.setVisibility(
            visiblePanes: dashboardVisible ? [gitPane] : stage.panes,
            windowVisible: window?.occlusionState.contains(.visible) == true
        )
    }

    /// Work can be left in a project that has no open tab now.
    func readClosedProjects() {
        guard let monitor = gitMonitor else { return }
        let known = monitor.allWorktrees.filter(\.info.isMain).map(\.info.path)
        let open = Set(monitor.snapshots.values.compactMap(\.mainPath))
        let folders = Set(known + recentProjects).subtracting(open)
        Task { await monitor.readProjects(folders.sorted()) }
    }

    func mainFolder(of path: String) -> String? {
        gitMonitor?.siblings(of: path).first(where: \.info.isMain)?.info.path
    }

    func worktreeName(_ info: WorktreeInfo) -> String {
        info.branch.map { GitBarText.displayBranch($0) } ?? (info.path as NSString).lastPathComponent
    }

    func worktreeRow(at path: String) -> WorktreeRowModel? {
        gitMonitor?.worktree(at: path).map(worktreeRow)
    }

    func worktreeRow(_ row: WorktreeSnapshot) -> WorktreeRowModel {
        var model = worktreeSummary(row)
        model.alsoChangedIn = gitMonitor?.sameFileWarnings(for: row.info.path).first?.text
        return model
    }

    /// Without the warnings, which compare every worktree with every other one.
    func worktreeSummary(_ row: WorktreeSnapshot) -> WorktreeRowModel {
        let path = row.info.path
        let pane = gitMonitor?.panes(in: path).first
        let agent = pane.map(store.status) ?? .noAgent
        let dirty = row.status.kind == .unknown ? nil : !row.status.isClean
        let changed = row.status.changedCount + row.status.newCount
        let state = WorktreeStateRule.state(
            gitError: dirty == nil, folderMissing: row.info.isMissing, agent: agent,
            conflict: row.conflict, dirty: dirty, commitsAhead: row.commitsAhead
        )
        let removal = RemovalRule.check(
            inUse: pane != nil, dirty: dirty, locked: row.info.isLocked,
            ignoredFiles: [], unmergedCommits: row.commitsAhead != 0
        )
        var step = BranchStep.next(
            state: state, changed: changed, commits: row.commitsAhead ?? 0, conflictFiles: row.conflictFiles,
            way: row.way, conflictBranch: row.base?.remoteName, hasAgent: agent != .noAgent, canRemove: removal.allowed,
            isMerged: row.info.head.map(mergedCommits.contains) ?? false
        )
        // The project folder is never deleted, and Claude is started there with "New agent".
        if row.info.isMain, step.action == .remove || step.action == .startClaude { step.action = nil }
        if step.action == .merge, !GitRunner.shared.supportsMerge { step.action = nil }
        if isStartingClaude(in: path) { (step.text, step.action) = ("Claude is starting", nil) }
        return WorktreeRowModel(
            id: path, title: worktreeName(row.info), isMain: row.info.isMain, state: state, step: step,
            tab: pane, tabTitle: pane.map(model.title), hasAgent: agent != .noAgent, changedCount: row.changedFiles.count,
            canRemove: removal.allowed, removeReason: removal.reason,
            conflictFiles: row.conflictFiles
        )
    }

    // MARK: Starting Claude

    /// The one way to start Claude in a new tab. The Agents page stays open and shows the new agent.
    /// `inFront` is for a new task from the terminals, where the tab is what the user asked for.
    @discardableResult
    func startClaude(
        in folder: String, title: String, command: String, worktree: String?, byUser: Bool = true, inFront: Bool = false
    ) -> PaneID {
        let staysOnPage = dashboardVisible
        let pane = openTab(in: folder, title: title, command: command, focused: inFront && !staysOnPage)
        startingAgents[pane] = StartingAgent(worktree: worktree)
        showStarting(pane, byUser: byUser)
        return pane
    }

    /// The Agents page goes to an agent that the user started there.
    func showStarting(_ pane: PaneID, byUser: Bool) {
        refreshUI()
        if byUser, dashboardVisible {
            dashboard?.model.page = .conversation
            dashboard?.select(pane.rawValue.uuidString)
        }
        dashboard?.reload()
    }

    /// Until Claude reports, or until its command ends without a report.
    func isStarting(_ pane: PaneID) -> Bool {
        guard let start = startingAgents[pane], store.status(of: pane) == .noAgent else { return false }
        return !start.takesLong || sessions[pane]?.hasRunningCommand() == true
    }

    /// Forgets starts that ended without a report, so a later command in that tab is not taken for Claude.
    func dropFailedStarts() {
        let failed = startingAgents.keys.filter { !isStarting($0) }
        guard !failed.isEmpty else { return }
        failed.forEach { startingAgents[$0] = nil }
        // Their tabs are no longer agents, so the tab bar shows them again.
        refreshUI()
    }

    func isStartingClaude(in path: String) -> Bool {
        startingAgents.contains { $0.value.worktree == path && isStarting($0.key) }
    }

    func mayStartClaude(in path: String) -> Bool {
        !isStartingClaude(in: path) && agents(in: path).isEmpty
    }

    /// Claude in a new tab, in the folder of the tab in front. The next agents use the same account.
    func openClaude(_ account: ClaudeAccount) {
        accounts.choose(account)
        let folder = directoryForNewPane()
        startClaude(in: folder, title: account.name, command: account.command, worktree: folder, inFront: true)
    }

    func startClaude(inWorktree path: String, prompt: String? = nil) {
        guard mayStartClaude(in: path) else { return }
        // Claude looks for the folder name in this one place. The branch can have any name.
        let name = (path as NSString).lastPathComponent
        let pane: PaneID?
        if let task = dashboard?.tasks.task(inWorktree: path), task.state == .stopped || task.state == .running {
            // Claude was quit, but its tab is still open.
            if task.state == .running { dashboard?.tasks.markStopped(task.id, reason: nil) }
            pane = reopenTask(task)
        } else if let main = mainFolder(of: path), WorktreeName.isAllowed(name),
                  path == "\(main)/\(GitLimits.worktreeFolder)/\(name)" {
            pane = startClaude(in: main, title: name, command: worktreeCommand(name, claude: accounts.chosen), worktree: path)
        } else {
            pane = startClaude(in: path, title: name, command: accounts.chosen.command, worktree: path)
        }
        guard let pane, let prompt else { return }
        pendingTasks[pane] = PendingGitTask(text: prompt)
        Task { await sendWhenReady(pane) }
    }

    // MARK: Buttons

    /// Every button for the next step of a branch, in the panel and on the Agents page.
    /// `pane` is the agent on the Agents page, which can share its folder with others.
    func perform(_ action: BranchAction, on path: String, pane: PaneID? = nil) {
        switch action {
        case .commit, .mergeIn:
            if let prompt = action.prompt { ask(prompt, in: path, pane: pane) }
        case .commitToNewBranch: presentNewBranch(path, pane: pane)
        case .pullRequest: presentPullRequest(path, pane: pane)
        case .merge: presentMerge(path)
        case .startClaude: startClaude(inWorktree: path)
        case .remove: removeWorktree(path)
        }
    }

    private func removeWorktree(_ path: String) {
        guard let main = mainFolder(of: path) else { return }
        Task {
            let remover = WorktreeRemover(runner: .shared)
            let isUsed = { [weak self] in
                guard let self else { return true }
                return gitMonitor?.panes(in: path).isEmpty == false || isStartingClaude(in: path)
            }
            let check = await remover.check(path, main: main, inUse: isUsed())
            guard check.allowed else {
                showGitNotice(check.reason ?? "This worktree cannot be removed.")
                return
            }
            let name = (path as NSString).lastPathComponent
            let title = "Remove the worktree \"\(name)\"?"
            guard await askGit(title, detail: check.reason, button: "Remove", destroys: true), !isUsed() else { return }
            if let problem = await remover.remove(path, main: main, keepsBranch: check.keepsBranch) {
                showGitNotice(problem)
            }
            refreshGit()
            readClosedProjects()
        }
    }
}
