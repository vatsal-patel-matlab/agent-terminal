import AgentCore
import Foundation

/// What the buttons and keys of the page do.
extension DashboardController {
    func makeActions() -> DashboardActions {
        DashboardActions(
            select: { [weak self] id in self?.select(id) },
            open: { [weak self] id in self?.open(id) },
            group: { [weak self] grouping in self?.grouping = grouping; self?.reload() },
            newTask: { [weak self] in self?.workspace.presentNewTask() },
            allow: { [weak self] in self?.allow() },
            deny: { [weak self] in self?.beginDeny() },
            sendDeny: { [weak self] in self?.sendDeny() },
            sendAnswer: { [weak self] in self?.sendAnswer() },
            press: { [weak self] action in self?.press(action) },
            runTry: { [weak self] in self?.runTry() },
            sendMessage: { [weak self] in self?.sendMessage() },
            removeMessage: { [weak self] id in self?.changeQueue { $0.remove(id, pane: $1) } },
            sendAgain: { [weak self] in self?.changeQueue { $0.sendAgain($1) } },
            pauseQueue: { [weak self] in self?.changeQueue { $0.pause($1) } },
            resumeQueue: { [weak self] in self?.changeQueue { $0.resume($1) } },
            clearFinished: { [weak self] in self?.clearFinished() },
            stopGroup: { [weak self] key in self?.stopGroup(key) },
            continueWaiting: { [weak self] in self?.workspace.continueWaitingTasks() }
        )
    }

    private func select(_ id: String) {
        guard id != selectedID else { return }
        selectedID = id
        model.messageProblem = nil
        model.showsTryIt = false
        reload()
    }

    func press(_ action: DashboardAction) {
        switch action {
        case .openTab: openSelectedTab()
        case .tryIt: beginTry()
        case .review: selectedPane().map(workspace.openReview)
        case .merge: mergeSelected()
        case .handOff: workspace.presentHandoff(from: selectedPane())
        case .stop: selectedPane().map(workspace.stopAgent)
        case .startNow: startSelectedTask()
        case .edit: editSelectedTask()
        case .remove: removeSelectedTask()
        case .reopen: openSelectedTask()
        }
    }

    // MARK: Talking

    /// Now if Claude is ready, otherwise into the queue of its tab.
    func sendMessage() {
        guard let detail = model.detail, let delivery = detail.delivery, delivery != .openTheTab,
              let pane = selectedPane(), let text = model.drafts[detail.id]
        else { return }
        if let problem = workspace.queue.say(text, to: pane) {
            model.messageProblem = QueueText.message(for: problem)
            return
        }
        model.drafts[detail.id] = nil
        model.messageProblem = nil
        reload()
    }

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
    private func shownRequest() -> HeldRequest? {
        model.detail?.request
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
        if result == .sent {
            allowLock.lock(at: Date())
            DispatchQueue.main.asyncAfter(deadline: .now() + AllowLock.seconds + 0.05) { [weak self] in self?.reload() }
        }
        reload()
    }

    func mergeSelected() {
        guard let pane = selectedPane(), let path = workspace.gitMonitor?.snapshot(for: pane)?.worktreePath else { return }
        workspace.focusPane(pane)
        workspace.presentMerge(path)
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

    func openSelectedTask() {
        guard let id = model.selectedRow?.task, let task = tasks.task(id) else { return }
        workspace.reopenTask(task)
    }

    func clearFinished() {
        tasks.clearAllFinished()
        saveTasks()
        reload()
    }

    func removeSelectedTask() {
        guard let id = model.selectedRow?.task else { return }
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
