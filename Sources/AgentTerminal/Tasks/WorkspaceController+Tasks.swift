import AgentCore
import Foundation

/// Starts tasks, and looks when a waiting one may start.
extension WorkspaceController {
    static let claudeCommand = "claude"

    func startWaitingTask(_ id: UUID, user: Bool = false) {
        guard var list = dashboard?.tasks else { return }
        let started = user ? list.beginUserStart(id) : list.beginStarting(id)
        guard started, let task = list.task(id) else { return }
        dashboard?.tasks = list
        dashboard?.saveTasks()
        Task { await launch(task, byUser: user) }
    }

    /// Opens the folder of a stopped task again. Claude starts, and no prompt is sent.
    @discardableResult
    func reopenTask(_ task: AgentTask) -> PaneID? {
        // Several agents may share the project folder, but a worktree has one.
        guard !task.usesWorktree || mayStartClaude(in: task.worktreePath) else { return nil }
        let pane = startClaude(
            in: task.projectFolder, title: task.name,
            command: task.usesWorktree ? worktreeCommand(task.name) : Self.claudeCommand, worktree: task.worktreePath
        )
        dashboard?.tasks.markReopened(task.id, pane: pane)
        dashboard?.saveTasks()
        return pane
    }

    func continueWaitingTasks() {
        dashboard?.tasks.allowContinue()
        dashboard?.continueBanner = false
        dashboard?.saveTasks()
        tryStartWaitingTasks()
    }

    func tryStartWaitingTasks() {
        Task { await startReadyTasks() }
    }

    func markMerged(worktree: String) {
        guard var list = dashboard?.tasks else { return }
        guard let task = list.task(inWorktree: worktree) else { return }
        list.markMerged(task.id, at: Date())
        dashboard?.tasks = list
        dashboard?.saveTasks()
        tryStartWaitingTasks()
    }

    func alsoContainsLine(for worktree: String) -> String? {
        guard let list = dashboard?.tasks else { return nil }
        guard let task = list.task(inWorktree: worktree) else { return nil }
        let names = StartRule.alsoContains(task: task, tasks: list.tasks)
        guard !names.isEmpty else { return nil }
        return "Also contains \(names.joined(separator: ", "))"
    }

    func startReadyTasks() async {
        guard let dashboard, dashboard.tasks.continueAfterRestart else { return }
        if dashboard.tasks.tasks.contains(where: { $0.state == .starting }) { return }
        for task in dashboard.tasks.waiting {
            let input = await startInput(for: task)
            let decision = StartRule.decide(input)
            switch decision {
            case .runTests(let id, let commit):
                dashboard.waitReasons[task.id] = "Testing \(dashboard.tasks.task(id)?.name ?? "a task")"
                runDependencyTests(id, commit: commit)
            case .start:
                dashboard.waitReasons[task.id] = nil
                startWaitingTask(task.id)
                return
            case .wait(let reason), .ask(let reason):
                dashboard.waitReasons[task.id] = reason
            }
        }
        dashboard.reload()
    }

    func startInput(for task: AgentTask) async -> StartInput {
        var predecessors: [UUID: PredecessorFacts] = [:]
        var gitError = false
        for id in task.start.waitsFor {
            let facts = await facts(for: id)
            predecessors[id] = facts
            if facts.gitError { gitError = true }
        }
        let main = task.projectFolder
        let commit = main.isEmpty ? nil : await GitRunner.shared.head(in: main)
        if task.start != .now, commit == nil, !main.isEmpty { gitError = true }
        let startCommit = task.start == .now ? (commit ?? "head") : commit
        return StartInput(
            task: task, tasks: dashboard?.tasks.tasks ?? [], predecessors: predecessors,
            continued: dashboard?.tasks.continueAfterRestart ?? true,
            testCommand: testCommand(for: main),
            gitError: gitError,
            mainFolderCommit: startCommit,
            anotherStarting: dashboard?.tasks.tasks.contains(where: { $0.state == .starting }) ?? false
        )
    }

    func facts(for id: UUID) async -> PredecessorFacts {
        guard let task = dashboard?.tasks.task(id) else {
            return PredecessorFacts(id: id, name: "a task", present: false)
        }
        let pane = task.pane
        let snap = pane.flatMap { gitMonitor?.snapshot(for: $0) }
        var inTarget: Bool? = task.state == .merged
        var gitError = false
        // Read again: the snapshot can be older than the last commit.
        var status: GitStatus?
        if task.state == .running {
            if let snap { status = await GitRunner.shared.status(in: snap.worktreePath) }
            if let commit = status?.commit, let branch = status?.branch, let main = snap?.mainPath,
               let target = snap?.targetBranch {
                inTarget = await GitRunner.shared.hasMergedWork(of: branch, commit: commit, in: target, directory: main)
            } else {
                inTarget = nil
            }
            gitError = status == nil || status?.kind == .unknown
        }
        let commit = status?.commit
        return PredecessorFacts(
            id: id, name: task.name, present: true, state: task.state,
            mergedInApp: task.state == .merged,
            commitsInTarget: inTarget,
            agentStatus: pane.map { store.status(of: $0) },
            finishedLastTurn: pane.map { dashboard?.activity.activity(of: $0).finishedLastTurn == true } ?? false,
            lastMessage: pane.flatMap { lastMessages[$0] },
            worktreeClean: status.map(\.isClean),
            commit: commit,
            branch: status?.branch,
            gitError: gitError,
            testedCommit: commit.flatMap { testResults[$0] == nil ? nil : $0 },
            testsPassed: commit.flatMap { testResults[$0] }
        )
    }

    /// Where a task starts and what is typed there. A worktree is made only for a task that asks for one.
    func startPlace(of task: AgentTask) -> (folder: String, command: String) {
        let asked = startFolders.removeValue(forKey: task.id)
        let fromRemote = pendingRemoteStart.remove(task.id) != nil
        if task.projectFolder.isEmpty { return (homeDirectory, Self.claudeCommand) }
        guard task.usesWorktree else { return (task.projectFolder, Self.claudeCommand) }
        if let folder = asked ?? testedFolder(for: task) { return (folder, worktreeCommand(task.name, base: "head")) }
        guard isGitFolder(task.projectFolder) else { return (task.projectFolder, Self.claudeCommand) }
        return (task.projectFolder, worktreeCommand(task.name, base: fromRemote ? "fresh" : "head"))
    }

    /// A task that waited for tests goes on from the work that passed them.
    private func testedFolder(for task: AgentTask) -> String? {
        guard case .afterTests(let id) = task.start, let pane = dashboard?.tasks.task(id)?.pane else { return nil }
        return gitMonitor?.snapshot(for: pane)?.worktreePath
    }

    /// `place` is for a worktree that exists already. `opened` runs before the first hook can arrive.
    func launch(
        _ task: AgentTask, byUser: Bool, place: (folder: String, command: String)? = nil, opened: (PaneID) -> Void = { _ in }
    ) async {
        let (folder, command) = place ?? startPlace(of: task)
        let isInFolder = place != nil || command == Self.claudeCommand
        let pane = startClaude(
            in: folder, title: task.name, command: command, worktree: isInFolder ? folder : task.worktreePath,
            byUser: byUser, inFront: byUser
        )
        opened(pane)
        pendingTasks[pane] = PendingGitTask(text: task.text)
        dashboard?.tasks.markRunning(task.id, pane: pane)
        dashboard?.saveTasks()
        await sendWhenReady(pane)
        Log.app.info("pane=\(pane, privacy: .public) task started")
    }

    func isGitFolder(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
            || gitMonitor?.snapshots.values.contains { $0.mainPath == path || $0.worktreePath == path } == true
    }

    func worktreeCommand(_ name: String) -> String {
        "\(Self.claudeCommand) --worktree \(name)"
    }

    func worktreeCommand(_ name: String, base: String) -> String {
        "\(worktreeCommand(name)) --settings '{\"worktree\":{\"baseRef\":\"\(base)\"}}'"
    }

    func runDependencyTests(_ id: UUID, commit: String) {
        guard let task = dashboard?.tasks.task(id), let pane = task.pane,
              let path = gitMonitor?.snapshot(for: pane)?.worktreePath,
              let command = testCommand(for: task.projectFolder), !testRunner.running
        else { return }
        Task {
            guard let result = await testRunner.run(command: command, in: path) else { return }
            let status = await GitRunner.shared.status(in: path)
            if !result.passed {
                testResults[commit] = false
            } else if status.isClean, status.commit == commit {
                // Tests of files that changed meanwhile say nothing about the commit.
                testResults[commit] = true
            }
            tryStartWaitingTasks()
        }
    }
}
