import AgentCore
import Foundation

extension RepositoryMonitor {
    func locate(folder: String) async -> (worktree: String, repository: String)? {
        guard GitPaths.exists(folder) else { return nil }
        let result = await runner.run(
            ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir"], in: folder, reading: true
        )
        let lines = GitPaths.lines(result.stdout)
        guard result.exitCode == 0, lines.count == 2 else { return nil }
        return (lines[0], lines[1])
    }

    /// In a submodule, Git lists its own data folder first and not the folder with the files.
    func worktrees(in worktree: String) async -> [WorktreeInfo]? {
        guard var listed = await runner.worktrees(in: worktree) else { return nil }
        if let first = listed.first, !listed.contains(where: { $0.path == worktree }), first.path.contains("/.git/") {
            listed[0].path = worktree
        }
        return listed
    }

    /// The first one listed is the main folder. Work is compared with it, or with the target of its pull request.
    func worktreeSnapshots(_ listed: [WorktreeInfo], known: [String: GitStatus]) async -> [WorktreeSnapshot] {
        var rows: [WorktreeSnapshot] = []
        guard let main = listed.first else { return rows }
        let remote = await runner.remoteBranches(in: main.path)
        for info in listed {
            let way = BranchWay.find(
                branch: info.branch, isMain: info.isMain, mainBranch: main.branch, remote: remote,
                chosen: chosenTarget(main.path)
            )
            let base = diffBase(way, remote: remote)
            var row = WorktreeSnapshot(
                info: info, way: way, base: base, status: .unknown, commitsAhead: nil, conflict: nil, conflictFiles: [], changedFiles: []
            )
            if !info.isMissing, GitPaths.exists(info.path) {
                if let status = known[info.path] {
                    row.status = status
                } else {
                    row.status = await runner.status(in: info.path, everyFile: true)
                }
                if let target = base?.commit ?? (way.isShared ? info.head : main.head), let commit = info.head {
                    let comparison = await comparison(target: target, commit: commit, in: info.path)
                    row.commitsAhead = comparison.ahead
                    row.conflict = comparison.test.conflict
                    row.conflictFiles = comparison.test.files
                    row.changedFiles = Set(comparison.files).union(row.status.changedFiles).sorted()
                }
            }
            rows.append(row)
        }
        return rows
    }

    private func diffBase(_ way: BranchWay, remote: RemoteBranches?) -> DiffBase? {
        guard !way.isShared, case .pullRequest(let branch) = way.goal, let remote, let commit = remote.commits[branch] else { return nil }
        return DiffBase(branch: branch, remote: remote.remote, commit: commit)
    }

    /// Two agents in one folder.
    func sharedFolderWarning(for pane: PaneID) -> String? {
        let places = snapshots.values.map { snapshot in
            PaneGitPlace(
                pane: snapshot.pane, tabTitle: panes?.tabTitle(for: snapshot.pane) ?? "",
                worktreePath: snapshot.worktreePath, repositoryPath: snapshot.repositoryPath,
                agentRunning: isAgentRunning(snapshot.pane), changedFiles: []
            )
        }
        return OverlapRule.warnings(places: places).first { $0.pane == pane }?.text
    }

    /// Files that another worktree of the repository also changed, with or without a tab there.
    func sameFileWarnings(for worktree: String) -> [OverlapWarning] {
        guard let (repository, rows) = worktreesByRepo.first(where: { $0.value.contains { $0.info.path == worktree } })
        else { return [] }
        let places = rows.map { row in
            PaneGitPlace(
                pane: nil, tabTitle: "", worktreePath: row.info.path, repositoryPath: repository,
                agentRunning: false, changedFiles: row.changedFiles
            )
        }
        return OverlapRule.warnings(places: places).filter { $0.worktreePath == worktree }
    }
}
