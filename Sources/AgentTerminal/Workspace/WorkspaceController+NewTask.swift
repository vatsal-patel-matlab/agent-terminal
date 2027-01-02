import AgentCore
import AppKit

/// A task that waits for Claude to start.
struct PendingGitTask {
    var text: String
    var claudeStarted = false
}

/// New agent task: a tab, Claude, and the first prompt. A worktree only when the user ticks it.
extension WorkspaceController {
    /// With `editing`, the sheet changes that waiting task instead of adding one.
    func presentNewTask(editing: AgentTask? = nil) {
        guard let window else { return }
        // A new account shows up in the open sheet.
        accounts.refreshIfOld()
        Task { await presentNewTask(on: window, editing: editing) }
    }

    private func presentNewTask(on window: NSWindow, editing: AgentTask?) async {
        let projects = await newTaskProjects(including: editing?.projectFolder)
        let focused = gitMonitor?.snapshot(for: model.focusedPane)?.mainPath
            ?? folder(of: model.focusedPane)
        let selected = projects.first { $0.id == editing?.projectFolder ?? focused }?.id ?? projects.first?.id ?? focused
        let wait = waitOptions(in: selected, for: editing?.id)
        let lastGoal = UserDefaults.standard.string(forKey: lastGoalKey(selected))
        newTaskSheet.present(
            on: window, projects: projects, selectedProjectID: selected, accounts: accounts,
            goals: dashboard?.tasks.goals ?? [], lastGoal: lastGoal, waitTasks: wait,
            editing: editing, needsWorktree: editing.map { dashboard?.tasks.isWaitedFor($0.id) == true } ?? false,
            onConnect: { [weak self] in self?.connectClaude() },
            onChooseFolder: { [weak self] in self?.chooseTaskFolder(editing: editing?.id) },
            onProjectChange: { [weak self] id in self?.refreshNewTaskProject(id, editing: editing?.id) },
            onStart: { [weak self] draft in self?.startNewTask(draft, editing: editing?.id) },
            onCancel: {}
        )
    }

    private func newTaskProjects(including edited: String?) async -> [NewTaskProject] {
        var folders = [edited].compactMap { $0 }
        for pane in model.tabs {
            let main = gitMonitor?.snapshot(for: pane)?.mainPath ?? folder(of: pane)
            if !main.isEmpty, !folders.contains(main) { folders.append(main) }
        }
        folders += recentProjects.filter { !folders.contains($0) && GitPaths.exists($0) }
        if folders.isEmpty { folders = [homeDirectory] }
        var projects: [NewTaskProject] = []
        for folder in folders {
            projects.append(await projectInfo(folder))
        }
        return projects
    }

    private func projectInfo(_ folder: String) async -> NewTaskProject {
        let runner = GitRunner.shared
        let status = await runner.status(in: folder)
        let isGit = status.kind != .unknown
        var branches: Set<String> = []
        var hides = false
        if isGit {
            let refs = await runner.run(["for-each-ref", "--format=%(refname:short)", "refs/heads"], in: folder, reading: true)
            branches = Set(GitPaths.lines(refs.stdout))
            hides = await !GitIgnoreCheck.isIgnored(in: folder, runner: runner)
        }
        return NewTaskProject(
            id: folder, name: (folder as NSString).lastPathComponent, isGit: isGit,
            branchName: status.branch ?? "no branch",
            uncommittedCount: status.changedCount + status.newCount,
            showHideWorktrees: hides, hasNoCommit: status.kind == .noCommits,
            existingFolders: worktreeFolders(in: folder), existingBranches: branches,
            hasTestCommand: StartRule.passesTestsBlockedReason(testCommand: testCommand(for: folder)) == nil,
            hasAgent: !agents(in: folder).isEmpty
        )
    }

    /// Tasks that already wait for the edited one are left out, so no circle can be made.
    private func waitOptions(in project: String, for edited: UUID?) -> [NewTaskWaitOption] {
        let list = dashboard?.tasks ?? TaskList()
        return (edited.map(list.offeredWaitTargets) ?? list.tasks)
            .filter { $0.projectFolder == project && $0.state != .merged && $0.usesWorktree }
            .map { NewTaskWaitOption(id: $0.id, name: $0.name) }
    }

    private func refreshNewTaskProject(_ id: String, editing: UUID?) {
        Task {
            let project = await projectInfo(id)
            let lastGoal = UserDefaults.standard.string(forKey: lastGoalKey(id))
            newTaskSheet.update(
                project: project, waitTasks: waitOptions(in: id, for: editing),
                goals: dashboard?.tasks.goals ?? [], lastGoal: lastGoal
            )
        }
    }

    private func chooseTaskFolder(editing: UUID?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        refreshNewTaskProject(url.resolvingSymlinksInPath().path, editing: editing)
    }

    /// From the disk, because a folder can be left there that Git no longer knows.
    func worktreeFolders(in main: String) -> Set<String> {
        let folder = (main as NSString).appendingPathComponent(GitLimits.worktreeFolder)
        return Set((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
    }

    private func startNewTask(_ draft: NewTaskDraft, editing: UUID?) {
        let project = draft.projectPath.isEmpty ? (gitMonitor?.snapshot(for: model.focusedPane)?.mainPath ?? "") : draft.projectPath
        if draft.usesWorktree {
            guard WorktreeName.isAllowed(draft.name) else { return }
        }
        if draft.hideWorktrees, draft.usesWorktree {
            let repository = gitMonitor?.snapshots.values.first { $0.mainPath == project }?.repositoryPath
            if let repository, !GitIgnoreCheck.hideWorktrees(commonDir: repository) {
                showGitNotice("The worktree folders could not be hidden from Git status.")
            }
        }
        // It may have started while the sheet was open.
        if let editing, dashboard?.tasks.task(editing)?.state != .waiting {
            showGitNotice("The task has already started, so it was not changed.")
            return
        }
        let task = AgentTask(
            id: editing ?? UUID(), text: draft.task.trimmingCharacters(in: .whitespacesAndNewlines),
            projectFolder: project, usesWorktree: draft.usesWorktree, name: draft.name, goal: draft.goal ?? "",
            start: draft.start(), state: .waiting, claudeFolder: draft.claude.folder
        )
        // Changing an old task says nothing about the next one.
        if editing == nil { accounts.choose(draft.claude) }
        if editing == nil {
            dashboard?.tasks.add(task)
            newTaskSheet.taskWasAdded()
        } else {
            dashboard?.tasks.update(task)
        }
        dashboard?.waitReasons[task.id] = nil
        noteRecentProject(project)
        dashboard?.saveTasks()
        if let goal = draft.goal, !goal.isEmpty {
            UserDefaults.standard.set(goal, forKey: lastGoalKey(project))
        }
        if draft.when == .now {
            if draft.usesWorktree, draft.startFrom == .latestFromRemote { pendingRemoteStart.insert(task.id) }
            startWaitingTask(task.id, user: true)
        } else {
            tryStartWaitingTasks()
        }
        dashboard?.reload()
        Log.git.info("new task added")
    }

    func claudeStarted(in pane: PaneID) {
        pendingTasks[pane]?.claudeStarted = true
        startingAgents[pane] = nil
        resumeOffers[pane] = nil
    }

    /// Claude reports its start a moment before it can take a prompt, so this looks again until it can.
    func sendWhenReady(_ pane: PaneID) async {
        let deadline = Date().addingTimeInterval(GitLimits.claudeStartTimeout)
        while let task = pendingTasks[pane] {
            if task.claudeStarted, task.text.isEmpty || trySendPrompt(task.text, to: pane) {
                pendingTasks[pane] = nil
                Log.git.info("pane=\(pane, privacy: .public) task sent")
                return
            }
            if Date() >= deadline {
                pendingTasks[pane] = nil
                await claudeDidNotStart(task)
                return
            }
            try? await Task.sleep(for: .seconds(GitLimits.promptRetryInterval))
        }
    }

    private func claudeDidNotStart(_ task: PendingGitTask) async {
        Log.git.error("task not sent started=\(task.claudeStarted, privacy: .public)")
        let text = "Claude did not start. Look at the tab."
        guard !task.text.isEmpty else { return showGitNotice(text) }
        if await askGit(text, detail: "The task was not sent:\n\n\(task.text)", button: "Copy task", cancel: "OK") {
            NSPasteboard.general.replace(with: task.text)
        }
    }

    private static let recentProjectsKey = "recentProjects"
    private static let recentProjectsLimit = 8

    var recentProjects: [String] {
        UserDefaults.standard.stringArray(forKey: Self.recentProjectsKey) ?? []
    }

    private func noteRecentProject(_ folder: String) {
        guard !folder.isEmpty else { return }
        let list = [folder] + recentProjects.filter { $0 != folder }
        UserDefaults.standard.set(Array(list.prefix(Self.recentProjectsLimit)), forKey: Self.recentProjectsKey)
    }

    private func lastGoalKey(_ project: String) -> String {
        "lastGoal.\(project)"
    }
}
