import AgentCore
import Foundation

/// The steps that ask first what goes where: a commit to a new branch, a pull request, a move to a separate copy.
extension WorkspaceController {
    func presentNewBranch(_ path: String, pane: PaneID?) {
        guard let window, let snapshot = gitMonitor?.worktree(at: path), let from = snapshot.info.branch else { return }
        Task {
            let taken = await localBranches(in: path)
            let name = WorktreeName.unused(WorktreeName.fromTask(workName(of: pane)), taken: taken)
            let files = snapshot.status.changedCount + snapshot.status.newCount
            let model = BranchPlanModel(plan: .newBranch(from: from, files: files), value: name)
            model.problem = { BranchPlan.isBranchName($0) ? (taken.contains($0) ? "The branch \($0) already exists." : nil) : Self.nameHint }
            planSheet.present(on: window, model: model) { [weak self] name in
                guard let self, let prompt = model.plan.prompt(name) else { return }
                // The pull request of this work goes back to where it started.
                rememberTarget(from, for: path)
                ask(prompt, in: path, pane: pane)
            }
        }
    }

    func presentPullRequest(_ path: String, pane: PaneID?) {
        guard let window, let snapshot = gitMonitor?.worktree(at: path), let branch = snapshot.info.branch,
              case .pullRequest(let target) = snapshot.way.goal
        else { return }
        Task {
            guard let remote = await GitRunner.shared.remoteBranches(in: path) else { return }
            let model = BranchPlanModel(plan: .pullRequest(branch: branch, commits: snapshot.commitsAhead ?? 0), value: target)
            model.targets = remote.targets.filter { $0 != branch }
            planSheet.present(on: window, model: model) { [weak self] target in
                guard let self else { return }
                rememberTarget(target, for: path)
                guard let prompt = model.plan.prompt(target) else {
                    showGitNotice("The name \(target) or \(branch) cannot be sent safely. Ask Claude in your own words.")
                    return
                }
                ask(prompt, in: path, pane: pane)
            }
        }
    }

    // MARK: Separate copy

    /// Only out of the project folder. A worktree is a separate copy already.
    func canMoveToCopy(_ pane: PaneID) -> Bool {
        guard let snapshot = gitMonitor?.snapshot(for: pane) else { return false }
        return snapshot.worktreePath == snapshot.mainPath && snapshot.status.commit != nil
    }

    /// Names of the other agents in the same folder.
    func neighbours(of pane: PaneID) -> [String] {
        guard let folder = gitMonitor?.snapshot(for: pane)?.worktreePath else { return [] }
        return agents(in: folder).filter { $0 != pane }.map(model.title)
    }

    func presentMoveToCopy(_ pane: PaneID) {
        guard let window, canMoveToCopy(pane), let snapshot = gitMonitor?.snapshot(for: pane), let main = snapshot.mainPath else { return }
        guard MessageDelivery(status: store.status(of: pane)) != .openTheTab else {
            showGitNotice("Claude stopped with an error. Look at its tab first.")
            return
        }
        Task {
            let folders = worktreeFolders(in: main), branches = await localBranches(in: main)
            let name = WorktreeName.free(forTask: workName(of: pane), existingFolders: folders, existingBranches: branches)
            let plan = BranchPlan.separateCopy(branch: snapshot.status.branch ?? "this commit", main: main)
            let model = BranchPlanModel(plan: plan, value: name)
            model.problem = { WorktreeName.refusal(name: $0, existingFolders: folders, existingBranches: branches) }
            planSheet.present(on: window, model: model) { [weak self] name in
                Task { await self?.moveToCopy(pane, name: name, main: main, prompt: plan.prompt(name)) }
            }
        }
    }

    private func moveToCopy(_ pane: PaneID, name: String, main: String, prompt: String?) async {
        guard let prompt else { return }
        switch await WorktreeMaker(runner: .shared).make(name: name, main: main) {
        case .failed(let problem):
            showGitNotice(problem)
        case .made:
            noteMoved(pane, name: name)
            ask(prompt, in: main, pane: pane)
        }
        refreshGit()
    }

    private func noteMoved(_ pane: PaneID, name: String) {
        guard var task = dashboard?.tasks.tasks.first(where: { $0.pane == pane }) else { return }
        task.usesWorktree = true
        task.name = name
        dashboard?.tasks.update(task)
        dashboard?.saveTasks()
    }

    // MARK: Asking

    /// This agent, or the one in the folder. Without one, Claude starts there and gets the prompt.
    func ask(_ prompt: String, in path: String, pane: PaneID?) {
        if dashboardVisible { dashboard?.show(page: .conversation) }
        if let pane, sessions[pane] != nil, store.status(of: pane) != .noAgent {
            _ = deliver(prompt, to: pane)
        } else if agents(in: path).isEmpty {
            startClaude(inWorktree: path, prompt: prompt)
        } else {
            askClaude(prompt, in: path)
        }
    }

    private func workName(of pane: PaneID?) -> String {
        guard let pane else { return "" }
        return dashboard?.tasks.tasks.first { $0.pane == pane }?.name ?? model.title(of: pane)
    }

    private func localBranches(in folder: String) async -> Set<String> {
        Set(await GitRunner.shared.localBranches(in: folder))
    }

    private static let nameHint = "Use letters, numbers, - and /, such as feature/login."

    // MARK: Target

    static func chosenTarget(for main: String) -> String? {
        UserDefaults.standard.string(forKey: targetKey(main))
    }

    private func rememberTarget(_ branch: String, for path: String) {
        guard let main = mainFolder(of: path) else { return }
        UserDefaults.standard.set(branch, forKey: Self.targetKey(main))
        refreshGit()
    }

    private static func targetKey(_ main: String) -> String { "pullRequestTarget.\(main)" }
}
