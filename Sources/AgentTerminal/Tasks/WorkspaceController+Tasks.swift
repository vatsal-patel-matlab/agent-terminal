import AgentCore
import Foundation

/// Starts tasks, and looks when a waiting one may start.
extension WorkspaceController {
    func startWaitingTask(_ id: UUID, user: Bool = false) {
        guard var list = dashboard?.tasks else { return }
        let started = user ? list.beginUserStart(id) : list.beginStarting(id)
        guard started, let task = list.task(id) else { return }
        dashboard?.tasks = list
        dashboard?.saveTasks()
        Task { await launch(task, byUser: user) }
    }

    /// Opens the folder of a stopped task again. Claude starts, and no prompt is sent.
    /// When its tab came back after a restart, its conversation goes on there, so the task is not open twice.
    @discardableResult
    func reopenTask(_ task: AgentTask) -> PaneID? {
        if let pane = resumeOffers.first(where: { $0.value.taskID == task.id })?.key {
            return resumeClaude(in: pane) ? pane : nil
        }
        // Several agents may share the project folder, but a worktree has one.
        guard !task.usesWorktree || mayStartClaude(in: task.worktreePath) else { return nil }
        let claude = accounts.account(in: task.claudeFolder)
        let pane = startClaude(
            in: task.projectFolder, title: task.name,
            command: task.usesWorktree ? worktreeCommand(task.name, claude: claude) : claude.command, worktree: task.worktreePath
        )
        linkTask(task, to: pane)
        return pane
    }

    func linkTask(_ task: AgentTask, to pane: PaneID) {
        dashboard?.tasks.markReopened(task.id, pane: pane)
        dashboard?.saveTasks()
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
        let claude = accounts.account(in: task.claudeFolder)
        if task.projectFolder.isEmpty { return (homeDirectory, claude.command) }
        guard task.usesWorktree else { return (task.projectFolder, claude.command) }
        if let folder = asked ?? testedFolder(for: task) { return (folder, worktreeCommand(task.name, base: "head", claude: claude)) }
        guard isGitFolder(task.projectFolder) else { return (task.projectFolder, claude.command) }
        return (task.projectFolder, worktreeCommand(task.name, base: fromRemote ? "fresh" : "head", claude: claude))
    }

    /// A task that waited for tests goes on from the work that passed them.
    private func testedFolder(for task: AgentTask) -> String? {
        guard case .afterTests(let id) = task.start, let pane = dashboard?.tasks.task(id)?.pane else { return nil }
        return gitMonitor?.snapshot(for: pane)?.worktreePath
    }

    func launch(_ task: AgentTask, byUser: Bool) async {
        let (folder, command) = startPlace(of: task)
        let isInFolder = command == accounts.account(in: task.claudeFolder).command
        let pane = startClaude(
            in: folder, title: task.name, command: command, worktree: isInFolder ? folder : task.worktreePath,
            byUser: byUser, inFront: byUser
        )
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

    func worktreeCommand(_ name: String, claude: ClaudeAccount) -> String {
        "\(claude.command) --worktree \(name)"
    }

    func worktreeCommand(_ name: String, base: String, claude: ClaudeAccount) -> String {
        "\(worktreeCommand(name, claude: claude)) --settings '{\"worktree\":{\"baseRef\":\"\(base)\"}}'"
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
