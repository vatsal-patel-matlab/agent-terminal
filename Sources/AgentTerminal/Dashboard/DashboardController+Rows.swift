import AgentCore
import Foundation

/// The rows of the list, from the store, the timeline and the tasks.
extension DashboardController {
    func agents() -> [DashboardAgent] {
        let starting = workspace.startingAgents.keys.filter(workspace.isStarting)
            .map { AgentSummary(pane: $0, status: .noAgent, isUnread: false) }
        return (workspace.store.summaries + starting).map { summary in
            let pane = summary.pane
            let project = workspace.projectName(of: pane)
            let task = tasks.tasks.first { $0.pane == pane }
            let goal = workspace.goal(of: pane)
            let note = health[pane]?.note(status: summary.status, now: Date())
            let open = activity.openTools(of: pane).last
            let last = activity.activity(of: pane).entries.last
            let isStarting = summary.status == .noAgent
            let status = isStarting ? "Starting" : summary.status.displayText ?? ""
            // A command that waits for permission is not running yet.
            let nowLine = summary.status.isWaitingOrAsking ? status : open?.text ?? last?.text ?? status
            return DashboardAgent(
                pane: pane, status: summary.status, isUnread: summary.isUnread,
                name: workspace.model.title(of: pane), project: project, goal: goal,
                taskText: task?.text, nowLine: nowLine, healthNote: note?.text,
                turnsCompleted: turnsCompleted(pane),
                worktree: isStarting
                    ? workspace.startingAgents[pane]?.worktree : workspace.gitMonitor?.snapshot(for: pane)?.worktreePath,
                isStarting: isStarting
            )
        }
    }

    /// Work that would be forgotten, because no agent and no task shows it.
    func worktreesWithoutAgent() -> [DashboardWorktree] {
        guard let monitor = workspace.gitMonitor else { return [] }
        let shown = Set(waitingTasks().compactMap(\.worktree))
        return monitor.allWorktrees.compactMap { snapshot in
            let path = snapshot.info.path
            guard !snapshot.info.isMain, !snapshot.info.isMissing, !shown.contains(path),
                  !monitor.panes(in: path).contains(where: monitor.isAgentRunning), !workspace.isStartingClaude(in: path)
            else { return nil }
            let row = workspace.worktreeSummary(snapshot)
            return DashboardWorktree(
                path: path, name: row.title,
                project: workspace.projectName(ofFolder: workspace.mainFolder(of: path) ?? path), line: row.step.text
            )
        }
    }

    func turnsCompleted(_ pane: PaneID) -> Int {
        activity.activity(of: pane).entries.filter { $0.mark == .finished }.count
    }

    func waitingTasks() -> [DashboardTask] {
        (tasks.waiting + tasks.tasks.filter { $0.state == .stopped }).map { task in
            DashboardTask(
                id: task.id, name: task.name,
                project: workspace.projectName(ofFolder: task.projectFolder),
                goal: task.goal.isEmpty ? nil : task.goal, text: task.text,
                waitLine: task.state == .stopped ? (task.stoppedReason ?? "Stopped") : waitLine(task),
                isStopped: task.state == .stopped,
                worktree: showsWork(of: task) ? task.worktreePath : nil
            )
        }
    }

    /// A task that has not started has done nothing in the project folder.
    private func showsWork(of task: AgentTask) -> Bool {
        (task.usesWorktree || task.state == .stopped) && GitPaths.exists(task.worktreePath)
    }

    func waitLine(_ task: AgentTask) -> String {
        if let reason = waitReasons[task.id] { return reason }
        switch task.start {
        case .now: return "Starts when you continue"
        case .afterMerged(let ids):
            let names = ids.compactMap { tasks.task($0)?.name }
            return names.isEmpty ? "Waiting" : "After \(names.joined(separator: ", ")) is merged"
        case .afterTests(let id):
            return "After \(tasks.task(id)?.name ?? "a task") passes tests"
        }
    }

    func viewRow(_ row: DashboardModel.Row, selected: Bool) -> DashboardRow {
        let pulse: [PulseSlot]
        if let pane = row.pane {
            pulse = activity.pulse(of: pane, now: Date()).map(slot)
        } else {
            pulse = []
        }
        let tone: DashboardNowTone
        switch row.status {
        case .waitingPermission, .askingQuestion: tone = .permission
        case .failed: tone = .failed
        case .done: tone = .done
        default: tone = row.nowLine.contains("error") ? .permission : .normal
        }
        return DashboardRow(
            id: row.id, pane: row.pane?.rawValue, task: row.taskID, worktree: row.worktree,
            mark: mark(row),
            name: row.name, project: row.project, nowLine: row.nowLine, nowTone: tone,
            pulse: pulse, waitLine: row.waitLine, metaLine: metaLine(row), timeText: timeText(row), selected: selected,
            isFinished: isFinished(row), context: row.pane.flatMap(workspace.context(of:))
        )
    }

    private func isFinished(_ row: DashboardModel.Row) -> Bool {
        guard let pane = row.pane else { return false }
        return row.status == .done || (row.status == .ready && activity.activity(of: pane).finishedLastTurn)
    }

    private func mark(_ row: DashboardModel.Row) -> DashboardMark {
        if let id = row.taskID { return tasks.task(id)?.state == .stopped ? .stopped : .later }
        if row.pane == nil { return .worktree }
        return row.status == .noAgent ? .starting : .status(row.status)
    }

    /// Where it works and how much is there, under what it does now.
    private func metaLine(_ row: DashboardModel.Row) -> String {
        var parts = grouping == .project ? [] : [row.project]
        if let git = row.pane.flatMap({ workspace.gitMonitor?.snapshot(for: $0) }) {
            let changed = git.status.changedCount + git.status.newCount
            if changed > 0 { parts.append("\(changed) changed") }
            let commits = workspace.gitMonitor?.worktree(at: git.worktreePath)?.commitsAhead ?? git.commitsAhead
            if commits > 0 { parts.append(commits == 1 ? "1 commit" : "\(commits) commits") }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    func slot(_ pulse: ActivityLog.Pulse) -> PulseSlot {
        switch pulse {
        case .quiet: return .nothing
        case .read: return .read
        case .run: return .run
        case .edit: return .edit
        case .wait: return .waiting
        case .fail: return .failed
        }
    }

    func timeText(_ row: DashboardModel.Row) -> String {
        guard let pane = row.pane, let last = workspace.store.statusSince(of: pane) else { return "" }
        let seconds = max(0, Int(Date().timeIntervalSince(last)))
        if seconds < 60 { return "\(seconds)s" }
        return seconds < 3600 ? "\(seconds / 60)m" : "\(seconds / 3600)h"
    }
}
