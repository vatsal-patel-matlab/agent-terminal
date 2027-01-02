import AgentCore
import Foundation

/// What the buttons and keys of the page do.
extension DashboardController {
    func makeActions() -> DashboardActions {
        DashboardActions(
            select: { [weak self] id in self?.select(id) },
            open: { [weak self] id in self?.open(id) },
            enterTerminal: { [weak self] in self?.leaveChanges() },
            group: { [weak self] grouping in self?.grouping = grouping; self?.reload() },
            newTask: { [weak self] in self?.workspace.presentNewTask() },
            allow: { [weak self] in self?.allow() },
            deny: { [weak self] in self?.beginDeny() },
            sendDeny: { [weak self] in self?.sendDeny() },
            sendAnswer: { [weak self] in self?.sendAnswer() },
            press: { [weak self] action in self?.press(action) },
            runTry: { [weak self] in self?.runTry() },
            removeMessage: { [weak self] id in self?.changeQueue { $0.remove(id, pane: $1) } },
            sendAgain: { [weak self] in self?.changeQueue { $0.sendAgain($1) } },
            pauseQueue: { [weak self] in self?.changeQueue { $0.pause($1) } },
            resumeQueue: { [weak self] in self?.changeQueue { $0.resume($1) } },
            clearFinished: { [weak self] in self?.clearFinished() },
            closeAgent: { [weak self] pane in self?.workspace.stopAgent(PaneID(rawValue: pane)) },
            stopGroup: { [weak self] key in self?.stopGroup(key) },
            continueWaiting: { [weak self] in self?.workspace.continueWaitingTasks() },
            showPage: { [weak self] page in
                if page == .conversation { self?.leaveChanges() } else { self?.show(page: page) }
            },
            continueAtReset: { [weak self] continues in
                self?.workspace.setContinue(continues, in: [self?.selectedPane()].compactMap { $0 })
            },
            nextStep: { [weak self] in self?.takeNextStep() }
        )
    }

    func select(_ id: String) {
        guard id != selectedID else { return }
        selectedID = id
        userMoved = true
        // A question that waits comes before the changes.
        if requests.oldest(in: UUID(uuidString: id).map(PaneID.init(rawValue:)) ?? PaneID()) != nil {
            model.page = .conversation
        }
        model.showsTryIt = false
        reload()
    }

    /// Like a click on a tab: type at once. On the changes page, only the agent changes.
    func open(_ id: String) {
        select(id)
        if model.shownPage == .conversation { focusTerminal() }
    }

    private func focusTerminal() {
        // The terminal is in the window one step later.
        DispatchQueue.main.async { [weak self] in
            guard let self, let pane = shownTerminal else { return }
            workspace.sessions[pane]?.focus()
        }
    }

    func press(_ action: DashboardAction) {
        switch action {
        case .openTab: openSelectedTab()
        case .tryIt: beginTry()
        case .moveToCopy: selectedPane().map(workspace.presentMoveToCopy)
        case .handOff: workspace.presentHandoff(from: selectedPane())
        case .stop: selectedPane().map(workspace.stopAgent)
        case .startNow: startSelectedTask()
        case .edit: editSelectedTask()
        case .remove: removeSelectedTask()
        case .reopen: startSelectedWorktree()
        case .removeWorktree: model.detail?.worktree.map { workspace.perform(.remove, on: $0.id) }
        }
    }

    // MARK: Pages

    func show(page: DeskPage) {
        model.page = page
        userMoved = true
        reload()
        guard model.shownPage != .conversation else { return }
        // The page is in the window one step later.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch model.shownPage {
            case .changes: workspace.review.panel.diff.focus()
            case .browser: workspace.browser?.focus()
            case .conversation: break
            }
        }
    }

    func toggle(page: DeskPage) {
        guard let detail = model.detail, page == .browser || detail.worktree != nil else { return }
        if model.shownPage == page { leaveChanges() } else { show(page: page) }
    }

    /// The terminal gets the keyboard. Without one, the list does.
    func leaveChanges() {
        show(page: .conversation)
        if shownTerminal != nil { focusTerminal() } else { focusList() }
    }

    /// The same keys that move between split terminals.
    func moveFocus(_ direction: FocusDirection) {
        switch direction {
        case .left: focusList()
        case .right: leaveChanges()
        case .up, .down: break
        }
    }

    private func focusList() {
        host.focus()
        model.timesShown += 1
    }

    // MARK: Queue

    private func changeQueue(_ change: (QueueController, PaneID) -> Void) {
        guard let pane = selectedPane() else { return }
        change(workspace.queue, pane)
        reload()
    }

    // MARK: Trying the work

    /// The running one if it is still open, otherwise asks for the command.
    private func beginTry() {
        guard let pane = selectedPane() else { return }
        if let open = tryPanes[pane], workspace.sessions[open] != nil {
            workspace.openPane(open)
            return
        }
        model.tryCommand = workspace.tryCommand(for: pane)
        model.showsTryIt = true
    }

    private func runTry() {
        guard let pane = selectedPane() else { return }
        model.showsTryIt = false
        tryPanes[pane] = workspace.tryWork(of: pane, command: model.tryCommand)
    }

    // MARK: Answering

    /// Only what the page shows can be answered, never a request that came a moment ago.
    func shownRequest() -> HeldRequest? {
        model.shownPage == .conversation ? model.detail?.request : nil
    }

    func allow() {
        // Command+Return while writing a reason must not allow the request.
        guard !model.denying, !allowLock.isLocked(at: Date()), let request = shownRequest() else { return }
        if case .question = request.content {
            sendAnswer()
            return
        }
        finish(requests.answer(request.id, .allow))
    }

    func sendDeny() {
        guard let request = shownRequest() else { return }
        finish(requests.answer(request.id, .deny(model.denyReason)))
    }

    func sendAnswer() {
        guard let request = shownRequest(),
              case .question(let form) = request.content
        else { return }
        let choices = model.inbox.choices[request.id] ?? Array(repeating: QuestionForm.Choice(), count: form.questions.count)
        finish(requests.answer(request.id, .answer(choices)))
    }

    private func finish(_ result: RequestController.AnswerResult) {
        model.denying = false
        if result == .sent { lockAllow() }
        reload()
    }

    func lockAllow() {
        allowLock.lock(at: Date())
        model.allowLocked = true
        DispatchQueue.main.asyncAfter(deadline: .now() + AllowLock.seconds + 0.05) { [weak self] in self?.reload() }
    }

    /// The next step of the chosen branch. A prompt to Claude shows up in its terminal.
    func takeNextStep() {
        guard let worktree = model.detail?.worktree, let action = worktree.step.action else { return }
        workspace.perform(action, on: worktree.id, pane: selectedPane())
        reload()
    }

    func startSelectedTask() {
        guard let id = model.selectedRow?.task else { return }
        workspace.startWaitingTask(id, user: true)
    }

    func beginDeny() {
        guard case .tool = shownRequest()?.content else { return }
        model.denyReason = ""
        model.denying = true
    }

    /// From here, the inbox or a notification.
    func noteAnswered(_ pane: PaneID) {
        activity.noteAnswered(pane: pane, at: Date())
        reload()
    }

    func editSelectedTask() {
        guard let id = model.selectedRow?.task, let task = tasks.task(id) else { return }
        workspace.presentNewTask(editing: task)
    }

    private func startSelectedWorktree() {
        if let id = model.selectedRow?.task, let task = tasks.task(id) {
            workspace.reopenTask(task)
        } else if let path = model.selectedRow?.worktree {
            workspace.perform(.startClaude, on: path)
        }
    }

    func clearFinished() {
        tasks.clearAllFinished()
        saveTasks()
        reload()
    }

    func removeSelectedTask() {
        guard let id = model.selectedRow?.task else { return }
        Task {
            let detail = "Its text is deleted. Its files stay."
            guard await workspace.askGit("Remove this task from the list?", detail: detail, button: "Remove", destroys: true)
            else { return }
            removeTask(id)
        }
    }

    private func removeTask(_ id: UUID) {
        tasks.remove(id)
        waitReasons[id] = nil
        saveTasks()
        workspace.tryStartWaitingTasks()
        reload()
    }

    func stopGroup(_ key: String) {
        if grouping == .project {
            workspace.stopAllAgents(group: .project(key))
        } else if grouping == .goal {
            workspace.stopAllAgents(group: .goal(key))
        }
    }
}
