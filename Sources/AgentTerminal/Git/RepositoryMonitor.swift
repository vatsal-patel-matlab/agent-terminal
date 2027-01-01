import AgentCore
import Foundation

/// The only place that keeps Git state. Agent status is read from `AgentStore`, never copied.
@MainActor
final class RepositoryMonitor {
    /// Something that is on screen changed.
    /// Where the user last sent a pull request of this project.
    var chosenTarget: (String) -> String? = { _ in nil }
    var onChange: (() -> Void)?
    /// Git was read again. A file can have new content while all counts stay the same.
    var onRefreshed: (() -> Void)?

    let runner: GitRunner
    let store: AgentStore
    weak var panes: GitPaneSource?

    private(set) var snapshots: [PaneID: PaneGitSnapshot] = [:]
    private(set) var worktreesByRepo: [String: [WorktreeSnapshot]] = [:]
    private var comparisons: [CommitPair: CommitComparison] = [:]
    private var lastMainCwd: [PaneID: String] = [:]
    private var lastHookRefresh: [PaneID: Date] = [:]
    private var laterRefresh: Set<PaneID> = []
    /// Worktrees that Git reads now, with the panes that want to be next.
    private var busy: [String: Set<PaneID>] = [:]
    private var visiblePanes: [PaneID] = []
    private var focusedPane: PaneID?
    private var timer: Timer?

    init(runner: GitRunner, store: AgentStore, panes: GitPaneSource) {
        self.runner = runner
        self.store = store
        self.panes = panes
    }

    func snapshot(for pane: PaneID) -> PaneGitSnapshot? {
        snapshots[pane]
    }

    var focusedWorktrees: [WorktreeSnapshot] {
        guard let pane = focusedPane, let repo = snapshots[pane]?.repositoryPath else { return [] }
        return worktreesByRepo[repo] ?? []
    }

    /// Worktrees of every repository that was read since the start.
    var allWorktrees: [WorktreeSnapshot] {
        worktreesByRepo.keys.sorted().flatMap { worktreesByRepo[$0] ?? [] }
    }

    /// Reads projects through their folder, because they may have no open tab.
    func readProjects(_ folders: [String]) async {
        for folder in folders {
            guard GitPaths.exists(folder) else {
                forget(folder)
                continue
            }
            guard let place = await locate(folder: folder), let listed = await worktrees(in: place.worktree) else { continue }
            let rows = await worktreeSnapshots(listed, known: [:])
            guard worktreesByRepo[place.repository] != rows else { continue }
            worktreesByRepo[place.repository] = rows
            onChange?()
        }
    }

    private func forget(_ main: String) {
        guard let gone = worktreesByRepo.first(where: { $0.value.first?.info.path == main })?.key else { return }
        worktreesByRepo[gone] = nil
        onChange?()
    }

    func worktree(at path: String) -> WorktreeSnapshot? {
        siblings(of: path).first { $0.info.path == path }
    }

    /// The worktrees of the same repository, the main folder first.
    func siblings(of path: String) -> [WorktreeSnapshot] {
        worktreesByRepo.values.first { $0.contains { $0.info.path == path } } ?? []
    }

    /// Any open tab of this repository, through which Git can be read again.
    func paneNear(_ path: String) -> PaneID? {
        let paths = Set(siblings(of: path).map(\.info.path))
        return snapshots.values.first { paths.contains($0.worktreePath) }?.pane
    }

    /// Panes in this folder. Those with an agent come first.
    func panes(in worktree: String) -> [PaneID] {
        let here = snapshots.values.filter { $0.worktreePath == worktree }.map(\.pane)
        return here.filter(isAgentRunning) + here.filter { !isAgentRunning($0) }
    }

    func isAgentRunning(_ pane: PaneID) -> Bool {
        store.status(of: pane) != .noAgent
    }

    func paneOpened(_ pane: PaneID) {
        refresh(pane: pane)
    }

    func paneClosed(_ pane: PaneID) {
        lastMainCwd[pane] = nil
        snapshots[pane] = nil
        lastHookRefresh[pane] = nil
        onChange?()
    }

    func paneFocused(_ pane: PaneID) {
        focusedPane = pane
        refresh(pane: pane)
    }

    /// At most once a second, but the last event always counts: it is often the one with the result.
    func hookReceived(pane: PaneID, event: HookEvent) {
        if let cwd = PaneFolderRule.cwd(from: event) {
            lastMainCwd[pane] = cwd
        }
        let wait = GitLimits.hookRefreshGap - Date().timeIntervalSince(lastHookRefresh[pane] ?? .distantPast)
        guard wait > 0 else {
            lastHookRefresh[pane] = Date()
            refresh(pane: pane)
            return
        }
        guard laterRefresh.insert(pane).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            laterRefresh.remove(pane)
            guard panes?.isOpen(pane) == true else { return }
            lastHookRefresh[pane] = Date()
            refresh(pane: pane)
        }
    }

    func setVisibility(visiblePanes: [PaneID], windowVisible: Bool) {
        self.visiblePanes = visiblePanes
        if !windowVisible {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: GitLimits.refreshInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.refreshVisible() }
            }
        }
    }

    private func refreshVisible() {
        visiblePanes.forEach(refresh)
    }

    private func refresh(pane: PaneID) {
        Task { await refreshNow(pane) }
    }

    /// One reader per worktree at a time. A pane that comes in between is read right after.
    func refreshNow(_ pane: PaneID) async {
        let folder = folder(of: pane)
        guard let folder, let place = await locate(folder: folder) else {
            if isStill(pane, in: folder) { store(nil, for: pane) }
            return
        }
        guard busy[place.worktree] == nil else {
            busy[place.worktree]?.insert(pane)
            return
        }
        busy[place.worktree] = []
        await read(pane, folder: folder, worktree: place.worktree, repository: place.repository)
        busy.removeValue(forKey: place.worktree)?.forEach(refresh)
    }

    /// The pane may have closed while Git was working, or gone to another folder. Then it is read again there.
    private func isStill(_ pane: PaneID, in folder: String?) -> Bool {
        guard panes?.isOpen(pane) == true else { return false }
        guard self.folder(of: pane) != folder else { return true }
        refresh(pane: pane)
        return false
    }

    private func read(_ pane: PaneID, folder: String, worktree: String, repository: String) async {
        let started = Date()
        let status = await runner.status(in: worktree, everyFile: true)
        let listed = await worktrees(in: worktree)
        let main = listed?.first
        var ahead = 0
        if let target = main?.head, let commit = status.commit {
            ahead = await comparison(target: target, commit: commit, in: worktree).ahead ?? 0
        }
        var rows: [WorktreeSnapshot]?
        // The Agents page lists the worktrees of every open repository.
        if let listed, pane == focusedPane || worktreesByRepo[repository] == nil {
            rows = await worktreeSnapshots(listed, known: [worktree: status])
        }
        guard isStill(pane, in: folder) else { return }
        if let rows, worktreesByRepo[repository] != rows {
            worktreesByRepo[repository] = rows
            onChange?()
        }
        store(PaneGitSnapshot(
            pane: pane, worktreePath: worktree, repositoryPath: repository, mainPath: main?.path,
            targetBranch: main?.branch, status: status, commitsAhead: ahead
        ), for: pane)
        onRefreshed?()
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        Log.git.debug("pane=\(pane, privacy: .public) refresh ms=\(ms, privacy: .public)")
    }

    private func store(_ snapshot: PaneGitSnapshot?, for pane: PaneID) {
        guard snapshots[pane] != snapshot else { return }
        snapshots[pane] = snapshot
        onChange?()
    }

    private func folder(of pane: PaneID) -> String? {
        PaneFolderRule.folder(
            agentRunning: isAgentRunning(pane), lastMainCwd: lastMainCwd[pane],
            shellDirectory: panes?.shellDirectory(for: pane)
        )
    }

    func comparison(target: String, commit: String, in directory: String) async -> CommitComparison {
        let pair = CommitPair(target: target, commit: commit)
        if let known = comparisons[pair] { return known }
        let names = await runner.run(["diff", "--name-only", "-z", "\(target)...\(commit)"], in: directory, reading: true)
        let result = CommitComparison(
            ahead: await runner.commitCount(from: target, to: commit, in: directory),
            test: await runner.mergeTest(target: target, commit: commit, in: directory),
            files: names.exitCode == 0 ? GitNUL.records(in: names.stdout) : []
        )
        // An error is asked again next time.
        if result.ahead != nil, result.test.conflict != nil, names.exitCode == 0 { comparisons[pair] = result }
        return result
    }
}
