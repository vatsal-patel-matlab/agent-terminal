import Foundation

/// Add, change, remove and group tasks. Status of a running agent is not copied here.
public struct TaskList: Equatable, Sendable {
    public private(set) var tasks: [AgentTask] = []
    /// False after a restart until Continue. A fresh list may start.
    public var continueAfterRestart = true

    public init(tasks: [AgentTask] = []) {
        self.tasks = tasks
    }

    public mutating func add(_ task: AgentTask) {
        guard !tasks.contains(where: { $0.id == task.id }) else { return }
        var stored = task
        stored.goal = task.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        tasks.append(stored)
    }

    public mutating func update(_ task: AgentTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var stored = task
        stored.goal = task.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.pane = tasks[index].pane
        tasks[index] = stored
    }

    public mutating func remove(_ id: UUID) {
        tasks.removeAll { $0.id == id }
    }

    public func task(_ id: UUID) -> AgentTask? {
        tasks.first { $0.id == id }
    }

    public func task(inWorktree path: String) -> AgentTask? {
        tasks.last { $0.worktreePath == path }
    }

    public var waiting: [AgentTask] {
        tasks.filter { $0.state == .waiting }
    }

    /// Goals still used by at least one task. An unused goal is gone.
    public var goals: [String] {
        var seen: [String] = []
        for task in tasks {
            let goal = task.goal.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !goal.isEmpty, !seen.contains(goal) else { continue }
            seen.append(goal)
        }
        return seen
    }

    public func groupedByProject() -> [(String, [AgentTask])] {
        group(by: \.projectFolder)
    }

    public func groupedByGoal() -> [(String, [AgentTask])] {
        group(by: \.goal)
    }

    /// Tasks that already wait for `id` cannot be chosen, so a circle cannot be drawn.
    public func canWait(for other: UUID, from id: UUID) -> Bool {
        if other == id { return false }
        guard let current = task(id), let candidate = task(other) else { return false }
        if candidate.projectFolder != current.projectFolder { return false }
        return !depends(other, on: id, seen: [])
    }

    /// Another task waits until this one is merged or tested, and that needs a branch of its own.
    public func isWaitedFor(_ id: UUID) -> Bool {
        tasks.contains { $0.start.waitsFor.contains(id) }
    }

    public func offeredWaitTargets(from id: UUID) -> [AgentTask] {
        tasks.filter { canWait(for: $0.id, from: id) }
    }

    public func circleIDs() -> Set<UUID> {
        var found: Set<UUID> = []
        for task in tasks where depends(task.id, on: task.id, seen: []) {
            found.insert(task.id)
        }
        return found
    }

    public mutating func markRestart() {
        for index in tasks.indices {
            tasks[index].pane = nil
            if tasks[index].state == .running || tasks[index].state == .starting {
                tasks[index].state = .stopped
                tasks[index].stoppedReason = TaskFile.restartStopReason
            }
        }
        continueAfterRestart = waiting.isEmpty
    }

    public mutating func allowContinue() {
        continueAfterRestart = true
    }

    public mutating func clearFinished(now: Date, keep: TimeInterval = TimeInterval(TaskFile.mergedKeepDays) * 24 * 3600) {
        tasks.removeAll { task in
            guard task.state == .merged, let merged = task.mergedAt else { return false }
            return now.timeIntervalSince(merged) >= keep
        }
    }

    public mutating func clearAllFinished() {
        tasks.removeAll { $0.state == .merged }
    }

    /// Same task never starts twice. After a restart, Continue must come first.
    public mutating func beginStarting(_ id: UUID) -> Bool {
        guard continueAfterRestart else { return false }
        return beginUserStart(id)
    }

    /// The user pressed Start now or wrote a task that starts now.
    public mutating func beginUserStart(_ id: UUID) -> Bool {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return false }
        guard tasks[index].state == .waiting || tasks[index].state == .stopped else { return false }
        tasks[index].state = .starting
        tasks[index].stoppedReason = nil
        return true
    }

    public mutating func markRunning(_ id: UUID, pane: PaneID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        guard tasks[index].state == .starting || tasks[index].state == .running else { return }
        tasks[index].state = .running
        tasks[index].pane = pane
    }

    /// The user opened a stopped task again. Nothing is sent to it.
    public mutating func markReopened(_ id: UUID, pane: PaneID) {
        guard let index = tasks.firstIndex(where: { $0.id == id }), tasks[index].state == .stopped else { return }
        tasks[index].state = .running
        tasks[index].pane = pane
        tasks[index].stoppedReason = nil
    }

    public mutating func markMerged(_ id: UUID, at date: Date) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].state = .merged
        tasks[index].pane = nil
        tasks[index].mergedAt = date
        tasks[index].stoppedReason = nil
    }

    public mutating func markStopped(_ id: UUID, reason: String?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].state = .stopped
        tasks[index].pane = nil
        tasks[index].stoppedReason = reason
    }

    private func group(by key: KeyPath<AgentTask, String>) -> [(String, [AgentTask])] {
        var order: [String] = []
        var buckets: [String: [AgentTask]] = [:]
        for task in tasks {
            let value = task[keyPath: key]
            if buckets[value] == nil { order.append(value) }
            buckets[value, default: []].append(task)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    private func depends(_ id: UUID, on target: UUID, seen: Set<UUID>) -> Bool {
        guard let task = task(id) else { return false }
        if seen.contains(id) { return false }
        var next = seen
        next.insert(id)
        for wait in task.start.waitsFor {
            if wait == target { return true }
            if depends(wait, on: target, seen: next) { return true }
        }
        return false
    }
}
