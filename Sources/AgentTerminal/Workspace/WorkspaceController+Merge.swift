import AgentCore
import AppKit

/// The merge sheet, its tests, and what its buttons do.
extension WorkspaceController {
    func presentMerge(_ path: String) {
        guard let window, let main = mainFolder(of: path),
              let info = gitMonitor?.worktree(at: path)?.info, let commit = info.head
        else { return }
        Task {
            guard let target = await GitRunner.shared.status(in: main).branch else {
                showGitNotice("The main folder has no branch.")
                return
            }
            let request = MergeRequest(
                commit: commit, branch: info.branch, worktree: path, main: main, targetBranch: target
            )
            let checks = await mergeChecks(request)
            let files = await GitRunner.shared.ignoredFiles(in: path)
            let tabs = gitMonitor?.panes(in: path) ?? []
            mergeSheet.present(
                on: window, title: "Merge \(worktreeName(info)) into \(target)", checks: checks,
                testsCommand: testCommand(for: main) ?? "", filesToDelete: files,
                alsoContains: alsoContainsLine(for: path), openTabs: tabs.map(model.title),
                actions: MergeSheet.Actions(
                    runTests: { [weak self] command in self?.runTests(command, for: request) },
                    stopTests: { [weak self] in self?.testRunner.stop() },
                    offer: { [weak self] offer in self?.accept(offer, for: request) },
                    review: { [weak self] in self?.reviewWorktree(path) },
                    merge: { [weak self] remove in self?.merge(request, namedFiles: remove ? files : nil, tabs: tabs) }
                )
            )
        }
    }

    private func mergeChecks(_ request: MergeRequest) async -> [MergeCheck] {
        MergeRule.checks(await mergeController.input(
            for: request, agents: workingAgents(request), testsPassed: testResults[request.commit]
        ))
    }

    private func workingAgents(_ request: MergeRequest) -> MergeController.Agents {
        let isBusy: (String) -> Bool = { [weak self] path in
            guard let self else { return true }
            return gitMonitor?.panes(in: path).contains { self.store.status(of: $0).isMidTurn } ?? true
        }
        return MergeController.Agents(inWorktree: isBusy(request.worktree), inMain: isBusy(request.main))
    }

    private func runTests(_ command: String, for request: MergeRequest) {
        UserDefaults.standard.set(command, forKey: testKey(request.main))
        testResults[request.commit] = nil
        mergeSheet.showTests(output: "", running: true)
        testRunner.onOutput = { [weak self] output in self?.mergeSheet.showTests(output: output, running: true) }
        Task {
            let isClean = await isUnchanged(request)
            guard let result = await testRunner.run(command: command, in: request.worktree) else { return }
            // Tests of changed files say nothing about the commit.
            if !result.passed {
                testResults[request.commit] = false
            } else if isClean, await isUnchanged(request) {
                testResults[request.commit] = true
            }
            mergeSheet.showTests(output: result.output, running: false)
            mergeSheet.show(checks: await mergeChecks(request))
        }
    }

    private func isUnchanged(_ request: MergeRequest) async -> Bool {
        let status = await GitRunner.shared.status(in: request.worktree)
        return status.isClean && status.commit == request.commit
    }

    private func merge(_ request: MergeRequest, namedFiles: [String]?, tabs: [PaneID]) {
        let cleanup = namedFiles.map { files in
            MergeController.Cleanup(
                namedFiles: files,
                inUse: { [weak self] in
                    guard let self, let gitMonitor else { return true }
                    return isStartingClaude(in: request.worktree)
                        || tabs.contains { self.store.status(of: $0).isMidTurn || !self.queue.queue(of: $0).items.isEmpty }
                        || !Set(gitMonitor.panes(in: request.worktree)).isSubset(of: tabs)
                },
                closeTabs: { [weak self] in tabs.filter { self?.sessions[$0] != nil }.forEach { self?.removePane($0) } }
            )
        }
        Task {
            let outcome = await mergeController.merge(request, agents: workingAgents(request), cleanup: cleanup)
            refreshGit()
            readClosedProjects()
            if outcome.succeeded { mergedCommits.insert(request.commit) }
            if outcome.succeeded { markMerged(worktree: request.worktree) }
            showGitNotice(outcome.message)
        }
    }

    private func accept(_ offer: MergeOffer, for request: MergeRequest) {
        if let prompt = offer.prompt {
            askClaude(prompt, in: request.worktree)
        } else {
            if let open = gitMonitor?.panes(in: request.main).first { openPane(open) } else { openTab(in: request.main) }
        }
    }

    func testKey(_ main: String) -> String {
        "gitTestCommand.\(main)"
    }

    func testCommand(for main: String) -> String? {
        UserDefaults.standard.string(forKey: testKey(main))
    }
}
