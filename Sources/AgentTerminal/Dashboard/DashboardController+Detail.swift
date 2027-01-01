import AgentCore
import Foundation

/// What the right side shows.
extension DashboardController {
    func fillDetail() {
        defer { holdUnreadRequest() }
        guard let row = model.selectedRow else {
            model.detail = nil
            return
        }
        var detail: DashboardDetail
        if let task = row.task {
            detail = taskDetail(row, id: task)
        } else if row.pane != nil {
            detail = agentDetail(row)
        } else {
            detail = DashboardDetail(
                id: row.id, name: row.name, mark: row.mark, meta: row.project, folder: row.worktree ?? "", controls: .worktree(hasTab: worktreeTab(row) != nil)
            )
        }
        detail.worktree = row.worktree.flatMap(workspace.worktreeRow(at:))
        // A half written comment keeps its page, also when the agent leaves this folder.
        if detail.worktree == nil, workspace.review.panel.isCommenting, detail.id == model.detail?.id {
            detail.worktree = model.detail?.worktree
        }
        detail.hasConversation = row.pane != nil || row.task != nil
        if detail.request?.id != model.detail?.request?.id { model.denying = false }
        model.detail = detail
        model.syncInbox()
        showReview()
    }

    /// A request that takes the place of another one, or comes with a page that the user did not choose,
    /// cannot be allowed at once: the keys were meant for what was there before.
    private func holdUnreadRequest() {
        let now = ShownRequest(row: model.detail?.id, page: model.shownPage, request: shownRequest()?.id)
        defer {
            lastShown = now
            userMoved = false
        }
        guard now.request != nil, now.request != lastShown.request else { return }
        let movedByItself = !userMoved && (now.row != lastShown.row || now.page != lastShown.page)
        guard lastShown.request != nil || (lastShown.row != nil && movedByItself) else { return }
        lockAllow()
    }

    /// The same review page as beside the terminals, so its comments are there too.
    private func showReview() {
        guard workspace.dashboardVisible, model.shownPage == .changes, let path = model.detail?.worktree?.id else { return }
        reviewBox.take(workspace.review.panel)
        workspace.reviewSource = nil
        workspace.review.show(path)
    }

    private func taskDetail(_ row: DashboardRow, id: UUID) -> DashboardDetail {
        let task = tasks.task(id)
        return DashboardDetail(
            id: row.id, name: row.name, mark: row.mark, meta: row.project, folder: task?.projectFolder ?? "",
            controls: .task(isStopped: task?.state == .stopped, canReopen: task.map { GitPaths.exists($0.worktreePath) } ?? false),
            task: DashboardTaskNote(text: row.nowLine, reason: row.waitLine ?? "")
        )
    }

    private func agentDetail(_ row: DashboardRow) -> DashboardDetail {
        let pane = selectedPane() ?? PaneID()
        let status = workspace.store.status(of: pane)
        let git = workspace.gitMonitor?.snapshot(for: pane)
        let queue = workspace.queue.queue(of: pane)
        let limit = workspace.limitState(of: pane)
        return DashboardDetail(
            id: row.id, name: row.name, mark: row.mark, meta: meta(row, pane: pane, git: git),
            folder: git?.worktreePath ?? workspace.folder(of: pane),
            context: workspace.context(of: pane),
            request: requests.oldest(in: pane),
            healthNote: limit?.note(now: Date()) ?? health[pane]?.note(status: status, now: Date())?.text,
            limit: limit,
            controls: .agent(
                isStarting: status == .noAgent, canMove: workspace.canMoveToCopy(pane)
            ),
            neighbours: workspace.canMoveToCopy(pane) ? workspace.neighbours(of: pane) : [],
            queue: queue.items.enumerated().map { index, item in
                DeskMessage(
                    id: item.id, text: item.text, isSending: index == 0 && queue.state == .sending, maybeSent: item.maybeSent
                )
            },
            queueNote: queue.pauseReason ?? (queue.showsSendNow ? "Not sent yet" : nil)
        )
    }

    private func meta(_ row: DashboardRow, pane: PaneID, git: PaneGitSnapshot?) -> String {
        var parts = [row.project]
        if let branch = git?.status.branch.map({ GitBarText.displayBranch($0) }), branch != row.name { parts.append(branch) }
        if let goal = workspace.goal(of: pane) { parts.append(goal) }
        return parts.joined(separator: "  ·  ")
    }
}
