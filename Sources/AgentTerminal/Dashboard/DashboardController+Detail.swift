import AgentCore
import Foundation

/// What the right side shows.
extension DashboardController {
    func fillDetail() {
        guard let row = model.selectedRow else {
            model.detail = nil
            return
        }
        let detail = row.task.map { taskDetail(row, id: $0) } ?? agentDetail(row)
        if detail.request?.id != model.detail?.request?.id { model.denying = false }
        model.detail = detail
        model.syncInbox()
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
        return DashboardDetail(
            id: row.id, name: row.name, mark: row.mark, meta: meta(row, pane: pane, git: git),
            folder: git?.worktreePath ?? workspace.folder(of: pane),
            request: requests.oldest(in: pane),
            healthNote: health[pane]?.note(status: status, now: Date())?.text,
            controls: .agent(
                isFinished: DashboardModel.isFinished(status: status, turnsCompleted: turnsCompleted(pane)),
                inGit: git != nil, hasOwnBranch: git != nil && git?.worktreePath != git?.mainPath
            ),
            turns: activity.turns(of: pane).map { deskTurn($0, status: status) },
            delivery: MessageDelivery(status: status),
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
        if let branch = git?.status.branch { parts.append(GitBarText.displayBranch(branch)) }
        let changed = workspace.changedFiles(of: pane).count
        if changed > 0 { parts.append(changed == 1 ? "1 changed file" : "\(changed) changed files") }
        if let goal = workspace.goal(of: pane) { parts.append(goal) }
        return parts.joined(separator: "  ·  ")
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    func deskTurn(_ turn: AgentTurn, status: AgentStatus) -> DeskTurn {
        let count = turn.steps.count
        let seconds = Int((turn.endedAt ?? Date()).timeIntervalSince(turn.startedAt))
        return DeskTurn(
            id: turn.id, timeText: Self.clock.string(from: turn.startedAt), prompt: turn.prompt,
            bars: turn.steps.map { slot(.from($0.kind)) }, steps: ActivityLog.grouped(turn.steps).map(deskStep),
            workText: "\(count == 1 ? "1 step" : "\(count) steps"), \(Self.durationText(seconds))",
            stateLine: stateLine(turn, status: status), reply: turn.reply
        )
    }

    private func stateLine(_ turn: AgentTurn, status: AgentStatus) -> DeskTurn.StateLine? {
        switch turn.state {
        case .finished: return nil
        case .failed: return .init(text: "Claude stopped with an error", isFailure: true)
        case .interrupted: return .init(text: "You stopped this", isFailure: false)
        case .working:
            // A command that waits for permission is not running yet.
            if status.isWaitingOrAsking { return .init(text: "Waiting for you", isFailure: false) }
            guard status == .working else { return nil }
            return .init(text: turn.steps.last { $0.open }?.text ?? "Thinking", isFailure: false)
        }
    }

    private func deskStep(_ entry: ActivityLog.Entry) -> DeskStep {
        DeskStep(
            id: entry.id, kind: slot(.from(entry.kind)), text: entry.text,
            duration: entry.open ? "now" : ToolStep.durationText(entry.durationMs) ?? "",
            indent: entry.agentID == nil ? 0 : 1, children: entry.grouped.map(deskStep)
        )
    }

    static func durationText(_ seconds: Int) -> String {
        seconds < 60 ? "\(max(0, seconds))s" : "\(seconds / 60)m \(seconds % 60)s"
    }
}
