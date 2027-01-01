import AgentCore
import Foundation

/// Opens the tabs of the last time, and offers to go on with their Claude conversations.
extension WorkspaceController {
    func savedWorkspace() -> SavedWorkspace {
        SavedWorkspace(model) { pane in
            SavedPane(folder: folder(of: pane), title: model.title(of: pane), session: savedSession(of: pane))
        }
    }

    /// An offer that was not used yet is kept for the next time.
    private func savedSession(of pane: PaneID) -> SavedSession? {
        guard var session = store.session(of: pane) else { return resumeOffers[pane] }
        session.taskID = dashboard?.tasks.tasks.first { $0.pane == pane }?.id
        return session
    }

    /// False when there was nothing to open.
    func restoreTabs() -> Bool {
        guard let (model, panes) = tabMemory?.lastTabs()?.opened() else { return false }
        self.model = model
        for pane in panes { resumeOffers[pane.id] = pane.saved.session }
        _ = startSessions(panes)
        Log.layouts.info("tabs restored count=\(panes.count, privacy: .public)")
        return true
    }

    /// Starts the shells of saved panes. Returns the panes whose folder is gone: they are in the home folder.
    func startSessions(_ panes: [OpenedPane]) -> Set<PaneID> {
        let moved = panes.filter { !GitPaths.isFolder($0.saved.folder) }
        let movedIDs = Set(moved.map(\.id))
        for pane in panes {
            startSession(pane.id, directory: movedIDs.contains(pane.id) ? homeDirectory : pane.saved.folder)
        }
        guard !moved.isEmpty else { return movedIDs }
        let lines = moved.map { pane in
            let command = pane.saved.startCommand == nil ? "" : " (its start command was not run)"
            return pane.saved.folder + command
        }
        Task {
            _ = await askGit(
                "Some folders are missing, so their tabs are in your home folder.",
                detail: lines.joined(separator: "\n"), button: nil
            )
        }
        return movedIDs
    }

    // MARK: Resume Claude

    func offersResume(_ pane: PaneID) -> Bool {
        resumeOffers[pane] != nil && store.status(of: pane) == .noAgent && !isStarting(pane)
    }

    var mayResumeFocusedPane: Bool {
        !dashboardVisible && offersResume(model.focusedPane)
    }

    func dismissResume(in pane: PaneID) {
        resumeOffers[pane] = nil
        refreshUI()
    }

    /// Only for a click or a key of the user. The offer stays until Claude has reported, in case it does not start.
    @discardableResult
    func resumeClaude(in pane: PaneID) -> Bool {
        guard offersResume(pane), let offer = resumeOffers[pane], let session = sessions[pane] else { return false }
        guard session.isShellInFront, !store.hasUnsentText(in: pane) else {
            showGitNotice("Something is running or typed in this tab. Finish it with Return, then resume Claude.")
            return false
        }
        let task = offer.taskID.flatMap { dashboard?.tasks.task($0) }
        if let task, task.usesWorktree, !mayStartClaude(in: task.worktreePath) {
            showGitNotice("Claude is already open in the worktree \"\(task.name)\".")
            return false
        }
        let account = offer.usableClaudeFolder.map(accounts.account) ?? accounts.chosen
        startingAgents[pane] = StartingAgent(worktree: task?.worktreePath ?? folder(of: pane))
        typeStartCommand(account.resumeCommand(offer), in: pane)
        if let task { linkTask(task, to: pane) }
        showStarting(pane, byUser: true)
        showOfferAgainIfNotStarted()
        return true
    }

    /// A conversation that Claude no longer has ends without a report.
    private func showOfferAgainIfNotStarted() {
        Task {
            try? await Task.sleep(for: .seconds(StartingAgent.normalSeconds + GitLimits.startCommandTimeout))
            dropFailedStarts()
            refreshUI()
        }
    }
}
