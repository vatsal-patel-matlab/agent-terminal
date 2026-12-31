import AgentCore
import AppKit

/// Connects the Git panel and the Git bars to the tabs.
extension WorkspaceController: GitPaneSource {
    func shellDirectory(for pane: PaneID) -> String? {
        sessions[pane]?.currentWorkingDirectory()
    }

    func tabTitle(for pane: PaneID) -> String {
        model.title(of: pane)
    }

    func isOpen(_ pane: PaneID) -> Bool {
        sessions[pane] != nil
    }

    func attachGitMonitor(_ monitor: RepositoryMonitor) {
        gitMonitor = monitor
        monitor.onChange = { [weak self] in
            self?.refreshUI()
            self?.refreshGitPanel()
            self?.dashboard?.reload()
            self?.tryStartWaitingTasks()
        }
        monitor.onRefreshed = { [weak self] in
            guard let self, gitPanelVisible, gitPanel.page == .review else { return }
            Task { await self.review.checkForChanges() }
        }
        sessions.keys.forEach(monitor.paneOpened)
        monitor.paneFocused(model.focusedPane)
    }

    func gitHook(pane: PaneID, event: HookEvent) {
        gitMonitor?.hookReceived(pane: pane, event: event)
        if case .sessionStart = event.kind, event.isMainAgent { claudeStarted(in: pane) }
    }

    func gitBarState(for pane: PaneID) -> PaneGitBarState {
        let snapshot = gitMonitor?.snapshot(for: pane)
        return PaneGitBarState(
            status: snapshot?.status, commitsAhead: snapshot?.commitsAhead ?? 0,
            sharedWith: gitMonitor?.sharedFolderWarning(for: pane),
            inGitFolder: snapshot != nil, visible: showGitBar
        )
    }

    func connectGitPanel() {
        gitPanel.onClose = { [weak self] in self?.hideGitPanel() }
        gitPanel.onFillWindow = { [weak self] in self?.toggleGitFill() }
        gitPanel.onSelectPage = { [weak self] page in self?.showGitPanel(page: page) }
        gitPanel.onResize = { [weak self] width in self?.resizeGitPanel(to: width) }
        gitPanel.worktrees.onNewTask = { [weak self] in self?.presentNewTask() }
        gitPanel.worktrees.onOpen = { [weak self] id in self?.openWorktree(id) }
        gitPanel.worktrees.onReview = { [weak self] id in self?.reviewWorktree(id) }
        gitPanel.worktrees.onMerge = { [weak self] id in self?.presentMerge(id) }
        gitPanel.worktrees.onRemove = { [weak self] id in self?.removeWorktree(id) }
        review.agentsIn = { [weak self] path in self?.agents(in: path) ?? [] }
        review.statusOf = { [weak self] pane in self?.store.status(of: pane) ?? .noAgent }
        review.warningsFor = { [weak self] path in self?.gitMonitor?.sameFileWarnings(for: path) ?? [] }
        review.choosePane = { [weak self] panes in self?.askForPane(panes) }
        review.deliver = { [weak self] text, pane in self?.deliver(text, to: pane) ?? false }
        review.onProblem = { [weak self] text in self?.showGitNotice(text) }
        review.panel.onEscape = { [weak self] in self?.focusTerminal() }
    }

    // MARK: Panel

    func toggleGitPanel() {
        if gitPanelVisible { hideGitPanel() } else { showGitPanel(page: .worktrees) }
    }

    func toggleGitFill() {
        let fills = !gitPanelFillsWindow
        gitPanelFillsWindow = fills
        showGitPanel(page: gitPanelVisible ? gitPanel.page : .review)
    }

    func toggleGitBar() {
        showGitBar.toggle()
        refreshUI()
    }

    func showGitPanel(page: GitPanelPage) {
        gitPanelVisible = true
        gitPanel.show(page: page)
        layoutGitPanel()
        refreshGitPanel()
        switch page {
        case .worktrees: gitPanel.worktrees.focus()
        case .review: review.panel.diff.focus()
        }
    }

    func hideGitPanel() {
        gitPanelVisible = false
        focusTerminal()
    }

    /// Back to the terminal, which a panel over the whole window would cover.
    func focusTerminal() {
        gitPanelFillsWindow = false
        layoutGitPanel()
        if !dashboardVisible {
            focusedSession()?.focus()
        }
    }

    func refreshGitPanel() {
        guard gitPanelVisible, let monitor = gitMonitor else { return }
        gitPanel.worktrees.update(worktreeRows(from: monitor))
        guard gitPanel.page == .review else { return }
        followFocusedPane(monitor)
        review.refreshHeader()
    }

    func openReview(for pane: PaneID) {
        focusPane(pane)
        reviewSource = nil
        showGitPanel(page: .review)
    }

    func reviewWorktree(_ path: String) {
        if let worktree = gitMonitor?.snapshot(for: model.focusedPane)?.worktreePath {
            reviewSource = (model.focusedPane, worktree)
        }
        review.show(path)
        showGitPanel(page: .review)
    }

    private func followFocusedPane(_ monitor: RepositoryMonitor) {
        guard let worktree = monitor.snapshot(for: model.focusedPane)?.worktreePath,
              reviewSource?.pane != model.focusedPane || reviewSource?.worktree != worktree,
              !review.panel.isCommenting
        else { return }
        reviewSource = (model.focusedPane, worktree)
        review.show(worktree)
    }

    func layoutGitPanel() {
        gitPanel.isHidden = !gitPanelVisible || dashboardVisible
        // The terminal keeps its size under a full panel, so its text is not wrapped again.
        paneLayout.isHidden = gitPanelFillsWindow || dashboardVisible
        paneLayoutTrailing?.constant = gitPanelVisible ? -gitPanelWidth : 0
        gitPanelWidthConstraint?.constant = gitPanelWidth
        gitPanelWidthConstraint?.isActive = !gitPanelFillsWindow
        gitPanelFillConstraint?.isActive = gitPanelFillsWindow
        gitPanel.setFillsWindow(gitPanelFillsWindow)
    }

    private func resizeGitPanel(to width: CGFloat) {
        guard let content = window?.contentView else { return }
        gitPanelWidth = max(Self.gitPanelMinWidth, min(width, content.bounds.width - Self.gitPanelMinWidth))
        UserDefaults.standard.set(Double(gitPanelWidth), forKey: Self.gitPanelWidthKey)
        layoutGitPanel()
    }

    // MARK: Worktrees

    private func worktreeRows(from monitor: RepositoryMonitor) -> [WorktreeRowModel] {
        monitor.focusedWorktrees.map { row in
            let pane = monitor.panes(in: row.info.path).first
            let unknown = row.status.kind == .unknown
            let state = WorktreeStateRule.state(
                gitError: unknown, folderMissing: row.info.isMissing, agent: pane.map(store.status) ?? .noAgent,
                conflict: row.conflict, dirty: unknown ? nil : !row.status.isClean, commitsAhead: row.commitsAhead
            )
            let removal = RemovalRule.check(
                inUse: pane != nil, dirty: unknown ? nil : !row.status.isClean, locked: row.info.isLocked,
                ignoredFiles: [], unmergedCommits: row.commitsAhead != 0
            )
            return WorktreeRowModel(
                id: row.info.path, title: worktreeName(row.info), branch: row.info.branch, isMain: row.info.isMain,
                state: state, tabTitle: pane.map(model.title), commitsAhead: row.commitsAhead ?? 0,
                changedCount: row.status.changedCount + row.status.newCount, conflictFiles: row.conflictFiles,
                // The sheet says what is missing and offers to ask Claude for it.
                canMerge: GitRunner.shared.supportsMerge && [.ready, .conflict, .notCommitted].contains(state),
                canRemove: removal.allowed, removeReason: removal.reason,
                alsoChangedIn: monitor.sameFileWarnings(for: row.info.path).first?.text
            )
        }
    }

    func worktreeName(_ info: WorktreeInfo) -> String {
        info.branch.map { GitBarText.displayBranch($0) } ?? (info.path as NSString).lastPathComponent
    }

    private func openWorktree(_ path: String) {
        if let pane = gitMonitor?.panes(in: path).first {
            openPane(pane)
            focusTerminal()
            return
        }
        // Claude looks for the folder name in this one place. The branch can have any name.
        let name = (path as NSString).lastPathComponent
        if let main = focusedMainFolder, WorktreeName.isAllowed(name), path == "\(main)/\(GitLimits.worktreeFolder)/\(name)" {
            openTab(in: main, title: name, command: "claude --worktree \(name)")
        } else {
            openTab(in: path)
        }
    }

    var focusedMainFolder: String? {
        gitMonitor?.snapshot(for: model.focusedPane)?.mainPath
    }

    /// The one way to a new tab in a chosen folder. The command is typed when the shell is ready.
    @discardableResult
    func openTab(in folder: String, title: String? = nil, command: String? = nil, focused: Bool = true) -> PaneID {
        let pane = PaneID()
        startSession(pane, directory: folder)
        model.addTab(pane, focused: focused)
        if let title { model.rename(pane, to: title) }
        if focused {
            refreshAfterUserFocus()
            focusTerminal()
        } else {
            refreshUI()
        }
        guard let command, let session = sessions[pane] else { return pane }
        let starter = StartCommand()
        startCommands[pane] = starter
        starter.start(
            command: command, session: session,
            paneOpen: { [weak self] in self?.sessions[pane] != nil },
            onNotReady: { [weak self] in
                self?.pendingTasks[pane] = nil
                self?.showGitNotice(StartCommand.notReadyMessage)
            }
        )
        return pane
    }

    private func removeWorktree(_ path: String) {
        guard let main = focusedMainFolder else { return }
        Task {
            let remover = WorktreeRemover(runner: .shared)
            let isUsed = { [weak self] in self?.gitMonitor?.panes(in: path).isEmpty == false }
            let check = await remover.check(path, main: main, inUse: isUsed())
            guard check.allowed else {
                showGitNotice(check.reason ?? "This worktree cannot be removed.")
                return
            }
            let name = (path as NSString).lastPathComponent
            guard await askGit("Remove the worktree \"\(name)\"?", detail: check.reason, button: "Remove"), !isUsed()
            else { return }
            if let problem = await remover.remove(path, main: main, keepsBranch: check.keepsBranch) {
                showGitNotice(problem)
            }
            gitMonitor?.paneFocused(model.focusedPane)
        }
    }

    // MARK: Messages

    private func agents(in path: String) -> [PaneID] {
        guard let monitor = gitMonitor else { return [] }
        return monitor.panes(in: path).filter(monitor.isAgentRunning)
    }

    /// Now if Claude is ready, into its queue if it is busy. False when neither worked.
    func deliver(_ text: String, to pane: PaneID) -> Bool {
        let situation = promptSituation(of: pane)
        if trySendPrompt(text, to: pane) { return true }
        if situation.status.isMidTurn {
            guard let problem = queue.add(text, to: pane) else { return true }
            showGitNotice(QueueText.message(for: problem))
        } else {
            showGitNotice(PromptRule.reason(text, in: situation) ?? PromptProblem.notReady)
        }
        return false
    }

    func askClaude(_ text: String, in path: String) {
        let agents = agents(in: path)
        guard let pane = agents.count > 1 ? askForPane(agents) : agents.first else {
            if agents.isEmpty { showGitNotice("Open Claude in this worktree first") }
            return
        }
        _ = deliver(text, to: pane)
    }

    private func askForPane(_ panes: [PaneID]) -> PaneID? {
        let alert = NSAlert()
        alert.messageText = "Which Claude should get this?"
        panes.forEach { alert.addButton(withTitle: model.title(of: $0)) }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return panes.indices.contains(index) ? panes[index] : nil
    }

    func showGitNotice(_ text: String) {
        Task { _ = await askGit(text, detail: nil, button: nil) }
    }

    /// A sheet on the window, so terminals go on. True when the button was pressed.
    func askGit(_ text: String, detail: String?, button: String?, cancel: String = "Cancel") async -> Bool {
        guard let window else { return false }
        let alert = NSAlert()
        alert.messageText = text
        alert.informativeText = detail ?? ""
        if let button { alert.addButton(withTitle: button) }
        alert.addButton(withTitle: button == nil ? "OK" : cancel)
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn && button != nil
    }
}
