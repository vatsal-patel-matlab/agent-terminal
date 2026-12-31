import AgentCore
import AppKit

/// A task that waits for Claude to start.
struct PendingGitTask {
    var text: String
    var claudeStarted = false
}

/// New agent task: a tab, a worktree, Claude, and the first prompt.
extension WorkspaceController {
    func presentNewTask() {
        guard let window else { return }
        Task { await presentNewTask(on: window) }
    }

    private func presentNewTask(on window: NSWindow) async {
        let snapshot = gitMonitor?.snapshot(for: model.focusedPane)
        let main = snapshot?.mainPath ?? ""
        let runner = GitRunner.shared
        var blocked: NewTaskBlock?
        if snapshot?.mainPath == nil {
            blocked = .notGitFolder
        } else if snapshot?.status.kind == .noCommits {
            blocked = .noCommitYet
        } else if !isClaudeConnected() {
            blocked = .claudeNotConnected
        }
        var status = GitStatus.unknown
        var branches: Set<String> = []
        var hides = false
        if let main = snapshot?.mainPath {
            status = await runner.status(in: main)
            let refs = await runner.run(["for-each-ref", "--format=%(refname:short)", "refs/heads"], in: main, reading: true)
            branches = Set(GitPaths.lines(refs.stdout))
            hides = await !GitIgnoreCheck.isIgnored(in: main, runner: runner)
        }
        newTaskSheet.present(
            on: window, repositoryName: (main as NSString).lastPathComponent, branchName: status.branch ?? "no branch",
            uncommittedCount: status.changedCount + status.newCount, showHideWorktrees: hides, blocked: blocked,
            existingFolders: worktreeFolders(in: main), existingBranches: branches,
            onStart: { [weak self] draft in self?.startNewTask(draft, main: main, repository: snapshot?.repositoryPath) },
            onCancel: {}
        )
    }

    /// From the disk, because a folder can be left there that Git no longer knows.
    private func worktreeFolders(in main: String) -> Set<String> {
        let folder = (main as NSString).appendingPathComponent(GitLimits.worktreeFolder)
        return Set((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
    }

    private func startNewTask(_ draft: NewTaskDraft, main: String, repository: String?) {
        guard WorktreeName.isAllowed(draft.name) else { return }
        if draft.hideWorktrees, let repository, !GitIgnoreCheck.hideWorktrees(commonDir: repository) {
            showGitNotice("The worktree folders could not be hidden from Git status.")
        }
        let base = draft.start == .currentCommit ? "head" : "fresh"
        let pane = openTab(
            in: main, title: draft.name,
            command: "claude --worktree \(draft.name) --settings '{\"worktree\":{\"baseRef\":\"\(base)\"}}'"
        )
        pendingTasks[pane] = PendingGitTask(text: draft.task.trimmingCharacters(in: .whitespacesAndNewlines))
        Task { await sendWhenReady(pane) }
        Log.git.info("pane=\(pane, privacy: .public) new task started")
    }

    func claudeStarted(in pane: PaneID) {
        pendingTasks[pane]?.claudeStarted = true
    }

    /// Claude reports its start a moment before it can take a prompt, so this looks again until it can.
    private func sendWhenReady(_ pane: PaneID) async {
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
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(task.text, forType: .string)
        }
    }
}
