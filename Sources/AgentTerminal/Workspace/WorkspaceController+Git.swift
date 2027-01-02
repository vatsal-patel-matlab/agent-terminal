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
        monitor.chosenTarget = Self.chosenTarget
        monitor.onChange = { [weak self] in
            self?.refreshUI()
            self?.refreshGitPanel()
            self?.dashboard?.reload()
            self?.tryStartWaitingTasks()
        }
        monitor.onRefreshed = { [weak self] in
            guard let self, reviewIsShown else { return }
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
        let snapshot = gitMonitor?.snapshot(for: pane), shared = gitMonitor?.sharedFolderWarning(for: pane)
        return PaneGitBarState(
            status: snapshot?.status, commitsAhead: snapshot?.commitsAhead ?? 0,
            sharedWith: shared, inGitFolder: snapshot != nil,
            visible: showGitBar && !isZenMode
                && (Density.current.alwaysShowsGitBar || GitBarText.isImportant(status: snapshot?.status, sharedWith: shared)),
            context: context(of: pane)
        )
    }

    func connectGitPanel() {
        gitPanel.onClose = { [weak self] in self?.hideGitPanel() }
        gitPanel.onFillWindow = { [weak self] in self?.toggleGitFill() }
        gitPanel.onSelectPage = { [weak self] page in self?.showGitPanel(page: page) }
        gitPanel.onResize = { [weak self] width in self?.resizeGitPanel(to: width) }
        gitPanel.worktrees.actions = WorktreeListActions(
            newTask: { [weak self] in self?.presentNewTask() },
            showChanges: { [weak self] id in self?.reviewWorktree(id) },
            goToTab: { [weak self] pane in self?.openPane(pane); self?.focusTerminal() },
            next: { [weak self] action, id in self?.perform(action, on: id) }
        )
        review.agentsIn = { [weak self] path in self?.agents(in: path) ?? [] }
        review.statusOf = { [weak self] pane in self?.store.status(of: pane) ?? .noAgent }
        review.baseOf = { [weak self] path in self?.gitMonitor?.worktree(at: path)?.base }
        review.warningsFor = { [weak self] path in self?.gitMonitor?.sameFileWarnings(for: path) ?? [] }
        review.choosePane = { [weak self] panes in self?.askForPane(panes) }
        review.deliver = { [weak self] text, pane in self?.deliver(text, to: pane) ?? false }
        review.onProblem = { [weak self] text in self?.showGitNotice(text) }
        connectSourceControl()
        review.panel.onEscape = { [weak self] in self?.leaveReview() }
    }

    // MARK: Panel

    /// The Agents page shows changes itself, so there the same key opens them there.
    /// The other page of an open panel is shown, the same one is closed.
    func toggleGitPanel(page: GitPanelPage = .review) {
        if isZenMode { return showGitPanel(page: page) }
        if dashboardVisible {
            dashboard?.toggle(page: page == .browser ? .browser : .changes)
            return
        }
        if gitPanelVisible, gitPanel.page == page { hideGitPanel() } else { showGitPanel(page: page) }
    }

    func toggleGitFill() {
        guard !dashboardVisible else { return }
        let fills = !gitPanelFillsWindow
        gitPanelFillsWindow = fills
        showGitPanel(page: gitPanelVisible ? gitPanel.page : .review)
    }

    func toggleGitBar() {
        showGitBar.toggle()
        refreshUI()
    }

    /// Nothing here ever closes the Agents page.
    func showGitPanel(page: GitPanelPage) {
        leaveZenMode()
        if dashboardVisible {
            dashboard?.show(page: page == .browser ? .browser : .changes)
            return
        }
        gitPanelVisible = true
        gitPanel.show(page: page)
        layoutGitPanel()
        // The shell may have changed its folder since Git was read.
        refreshGit()
        refreshGitPanel()
        switch page {
        case .worktrees: gitPanel.worktrees.focus()
        case .review: review.panel.focusFiles()
        case .browser: browser?.focus()
        }
    }

    private var reviewIsShown: Bool {
        dashboardVisible ? dashboard?.model.shownPage == .changes : gitPanelVisible && gitPanel.page == .review
    }

    private func leaveReview() {
        if dashboardVisible { dashboard?.leaveChanges() } else { focusTerminal() }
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
        guard gitPanelVisible, !dashboardVisible, let monitor = gitMonitor else { return }
        gitPanel.worktrees.update(monitor.focusedWorktrees.map(worktreeRow))
        gitPanel.worktreeCount = monitor.focusedWorktrees.count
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

    /// Behind the Agents page, or behind a Changes panel over the whole window.
    var hidesPanes: Bool { dashboardVisible || gitPanelFillsWindow && !isZenMode }

    func layoutGitPanel() {
        let showsPanel = gitPanelVisible && !isZenMode
        gitPanel.isHidden = !showsPanel || dashboardVisible
        // The terminal keeps its size under a full panel, so its text is not wrapped again.
        paneLayout.isHidden = hidesPanes
        let widths = layoutSidebar()
        paneLayoutTrailing?.constant = showsPanel ? -(widths.gitPanel + Theme.paneGap) : 0
        gitPanelWidthConstraint?.constant = widths.gitPanel
        gitPanelWidthConstraint?.isActive = !gitPanelFillsWindow
        gitPanelFillConstraint?.isActive = gitPanelFillsWindow
        gitPanel.setFillsWindow(gitPanelFillsWindow)
        if !gitPanel.isHidden { gitPanel.takeReview() }
        placeBrowser()
    }

    private func resizeGitPanel(to width: CGFloat) {
        guard let content = window?.contentView else { return }
        gitPanelWidth = max(Self.gitPanelMinWidth, min(width, content.bounds.width - Self.gitPanelMinWidth))
        UserDefaults.standard.set(Double(gitPanelWidth), forKey: Self.gitPanelWidthKey)
        layoutGitPanel()
    }

    // MARK: Tabs

    /// The one way to a new tab in a chosen folder. The command is typed when the shell is ready.
    @discardableResult
    func openTab(in folder: String, title: String? = nil, command: String? = nil, focused: Bool = true) -> PaneID {
        let pane = PaneID()
        startSession(pane, directory: folder)
        model.addTab(pane, focused: focused)
        if let title { model.rename(pane, to: title) }
        if focused {
            // A new tab behind the Agents page would look like nothing happened.
            dashboardVisible = false
            refreshAfterUserFocus()
            focusTerminal()
        } else {
            refreshUI()
        }
        if let command { typeStartCommand(command, in: pane) }
        return pane
    }

    /// The one way to run a command that the user chose in a tab. It is typed when the shell is ready.
    /// No message is shown when the app does it by itself.
    func typeStartCommand(_ command: String, in pane: PaneID, byUser: Bool = true) {
        guard let session = sessions[pane] else { return }
        startCommands[pane]?.stop()
        let starter = StartCommand()
        startCommands[pane] = starter
        starter.start(
            command: command, session: session,
            paneOpen: { [weak self] in self?.sessions[pane] != nil },
            onTyped: { [weak self] in self?.startingAgents[pane]?.typedAt = Date() },
            onNotReady: { [weak self] in
                self?.startingAgents[pane] = nil
                self?.pendingTasks[pane] = nil
                if byUser {
                    self?.showGitNotice(StartCommand.notReadyMessage)
                } else {
                    self?.logNotResumed(pane, reason: "shell not ready")
                }
            }
        )
    }

    // MARK: Messages

    func agents(in path: String) -> [PaneID] {
        guard let monitor = gitMonitor else { return [] }
        return monitor.panes(in: path).filter(monitor.isAgentRunning)
    }

    /// Now if Claude is ready, into its queue if it is busy. False when neither worked.
    func deliver(_ text: String, to pane: PaneID) -> Bool {
        guard let problem = deliveryProblem(text, to: pane) else { return true }
        showGitNotice(problem)
        return false
    }

    /// Delivers the text the same way. Nil when it worked, else why not.
    func deliveryProblem(_ text: String, to pane: PaneID) -> String? {
        let situation = promptSituation(of: pane)
        if trySendPrompt(text, to: pane) { return nil }
        guard situation.status.isMidTurn else {
            return PromptRule.reason(text, in: situation) ?? PromptProblem.notReady
        }
        return queue.add(text, to: pane).map(QueueText.message)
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
    /// `destroys`: the button deletes something that cannot be brought back.
    func askGit(
        _ text: String, detail: String?, button: String?, cancel: String = "Cancel", destroys: Bool = false
    ) async -> Bool {
        guard let window else { return false }
        let alert = CloseConfirmation.question(
            text, detail: detail ?? "", button: button, cancel: cancel, destroys: destroys
        )
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn && button != nil
    }
}
