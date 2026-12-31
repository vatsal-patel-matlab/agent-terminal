import AgentCore
import Foundation

/// The rows of the list, from the store, the timeline and the tasks.
extension DashboardController {
    func agents() -> [DashboardAgent] {
        workspace.store.summaries.map { summary in
            let pane = summary.pane
            let project = workspace.projectName(of: pane)
            let task = tasks.tasks.first { $0.pane == pane }
            let goal = workspace.goal(of: pane)
            let note = health[pane]?.note(status: summary.status, now: Date())
            let open = activity.openTools(of: pane).last
            let last = activity.activity(of: pane).entries.last
            let status = summary.status.displayText ?? ""
            // A command that waits for permission is not running yet.
            let nowLine = summary.status.isWaitingOrAsking ? status : open?.text ?? last?.text ?? status
            return DashboardAgent(
                pane: pane, status: summary.status, isUnread: summary.isUnread,
                name: workspace.model.title(of: pane), project: project, goal: goal,
                taskText: task?.text, nowLine: nowLine, healthNote: note?.text,
                turnsCompleted: turnsCompleted(pane)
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
                isStopped: task.state == .stopped
            )
        }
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
            id: row.id, pane: row.pane?.rawValue, task: row.taskID,
            mark: mark(row),
            name: row.name, project: row.project, nowLine: row.nowLine, nowTone: tone,
            pulse: pulse, waitLine: row.waitLine, timeText: timeText(row), selected: selected
        )
    }

    private func mark(_ row: DashboardModel.Row) -> DashboardMark {
        guard let id = row.taskID else { return .status(row.status) }
        return tasks.task(id)?.state == .stopped ? .stopped : .later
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
        return seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m"
    }
}
