import AgentCore
import AppKit

/// Reads the state of one folder and does what its buttons say. Every write goes through `run`.
@MainActor
final class SourceControlController {
    struct Question {
        var text: String
        var detail: String
        var button: String
        var destroys = false
    }

    let model = SourceControlModel()
    var isAgentWorking: (String) -> Bool = { _ in false }
    var nextStep: (String) -> BranchAction? = { _ in nil }
    var perform: (BranchAction, String) -> Void = { _, _ in }
    var confirm: (Question) async -> Bool = { _ in false }
    var askName: (Question) async -> String? = { _ in nil }
    /// Something in the repository was changed here.
    var onChanged: () -> Void = {}

    private(set) var folder: String?
    private let maker: ChangeMaker
    private let defaults: UserDefaults
    private var refreshNumber = 0
    private var readCommitsFor: CommitsKey?

    private struct CommitsKey: Equatable {
        var commit: String?
        var ahead: Int?
        var upstream: String?
    }

    init(maker: ChangeMaker, defaults: UserDefaults = .standard) {
        self.maker = maker
        self.defaults = defaults
    }

    private var runner: GitRunner { maker.runner }

    // MARK: Reading

    func show(_ path: String) {
        guard path != folder else { return }
        saveDraft()
        folder = path
        readCommitsFor = nil
        model.status = .unknown
        model.sync = nil
        model.commits = []
        model.problem = nil
        model.message = defaults.string(forKey: Self.draftKey(path)) ?? ""
    }

    func refresh() async {
        guard let folder else { return }
        refreshNumber += 1
        let number = refreshNumber
        let status = await runner.changes(in: folder) ?? .unknown
        let remotes = await runner.remotes(in: folder)
        let branches = await runner.localBranches(in: folder)
        let key = CommitsKey(commit: status.commit, ahead: status.ahead, upstream: status.upstream)
        let commits = key == readCommitsFor ? nil : await runner.log(in: folder)
        // Another folder was chosen, or something newer is already being read.
        guard number == refreshNumber, folder == self.folder else { return }
        if let commits {
            model.commits = commits
            readCommitsFor = key
        }
        if status != model.status { model.status = status }
        let sync = SyncStep.find(status: status, remotes: remotes)
        if sync != model.sync { model.sync = sync }
        if branches != model.branches { model.branches = branches }
        refreshAgents()
    }

    func refreshAgents() {
        guard let folder else { return }
        let working = isAgentWorking(folder), next = nextStep(folder)
        if working != model.isAgentWorking { model.isAgentWorking = working }
        if next != model.nextStep { model.nextStep = next }
    }

    // MARK: Files

    func toggleStage(_ items: [ChangeItem]) async {
        guard let kind = items.first?.kind else { return }
        let files = items.map(\.file), maker = maker
        await run(kind == .staged ? "Unstaging…" : "Staging…") { folder in
            kind == .staged ? await maker.unstage(files, in: folder) : await maker.stage(files, in: folder)
        }
    }

    func stage(_ hunk: DiffHunk) async {
        let isStaged: Bool
        switch model.selected {
        case .staged: isStaged = true
        case .unstaged: isStaged = false
        case .allChanges, .notCommitted, .conflict, .commit: return
        }
        guard let path = model.selected.file else { return }
        let maker = maker
        await run(isStaged ? "Unstaging…" : "Staging…") { await maker.stage(hunk, of: path, staged: isStaged, in: $0) }
    }

    func discard(_ items: [ChangeItem]) async {
        let files = items.filter { $0.kind == .unstaged }.map(\.file)
        guard let first = files.first else { return }
        let staged = Set(model.changes.staged.map(\.path))
        let what = files.count == 1 ? "in \(VisibleText.show(first.name))" : "in \(files.count) files"
        var detail = files.count == 1 ? "The file as it is now goes to the Trash." : "The files as they are now go to the Trash."
        if files.contains(where: { staged.contains($0.path) }) { detail += " What you staged stays." }
        let question = Question(text: "Discard the changes \(what)?", detail: detail, button: "Discard", destroys: true)
        guard await confirm(question) else { return }
        let maker = maker
        await run("Discarding…") { folder in
            for file in files {
                if let problem = await maker.discard(file, in: folder) { return problem }
            }
            return nil
        }
    }

    // MARK: Commits

    func commit() async {
        guard model.rule.problem == nil else { return }
        let shown = model.changes, message = model.message.trimmingCharacters(in: .whitespacesAndNewlines), maker = maker
        let worked = await run("Committing…") { await maker.commit(shown, message: message, in: $0) }
        // The words stay when it failed.
        if worked { model.message = "" }
        saveDraft()
    }

    func undo(_ commit: CommitEntry) async {
        let maker = maker
        let worked = await run("Undoing…") { await maker.undo(commit, in: $0) }
        if worked, model.message.isEmpty {
            model.message = commit.subject
            saveDraft()
        }
    }

    func saveDraft() {
        guard let folder else { return }
        let draft = model.message.isEmpty ? nil : model.message
        defaults.set(draft, forKey: Self.draftKey(folder))
    }

    private static func draftKey(_ folder: String) -> String { "commitDraft.\(folder)" }

    // MARK: Remote and branches

    func sync() async {
        guard let sync = model.sync, let branch = model.status.branch, let folder else { return }
        let maker = maker
        switch sync {
        case .publish(let remote), .push(_, let remote):
            guard await mayPush(branch, sync: sync) else { return }
            await run("Pushing…") { await maker.push(branch, to: remote, in: $0) }
        case .pull(_, let remote):
            guard !stopsForAgent("Pull") else { return }
            await run("Pulling…") { await maker.pull(branch, from: remote, in: $0) }
        case .diverged(_, _, let remote):
            perform(.mergeIn(branch: "\(remote)/\(branch)"), folder)
        case .upToDate:
            await fetch()
        }
    }

    func fetch() async {
        guard let remote = model.sync?.remote else { return }
        let maker = maker
        await run("Fetching…") { await maker.fetch(remote, in: $0) }
    }

    /// Commits on a branch of the team reach everybody, so that is asked.
    private func mayPush(_ branch: String, sync: SyncStep) async -> Bool {
        guard let folder, let known = await runner.remoteBranches(in: folder), known.isShared(branch) else { return true }
        return await confirm(Question(
            text: "\(sync.title) to \(sync.remote)/\(branch)?",
            detail: "\(branch) is a shared branch. Everybody who uses it gets these commits.", button: "Push"
        ))
    }

    func switchTo(_ branch: String, isNew: Bool = false) async {
        guard branch != model.status.branch, isNew || !stopsForAgent("Switch the branch") else { return }
        let maker = maker
        await run("Switching…") { await maker.switchTo(branch, isNew: isNew, in: $0) }
    }

    func newBranch() async {
        guard !stopsForAgent("Make a branch") else { return }
        let question = Question(
            text: "New branch", detail: "It starts at the commit you are on. Open changes come along.", button: "Create"
        )
        guard let name = await askName(question)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return }
        guard BranchPlan.isBranchName(name) else {
            model.problem = "Use letters, numbers, - and /, such as feature/login."
            return
        }
        await switchTo(name, isNew: true)
    }

    /// Files must not change under an agent in the middle of its work.
    private func stopsForAgent(_ what: String) -> Bool {
        guard let folder, isAgentWorking(folder) else { return false }
        model.problem = "\(what) when Claude is done. It is working in this folder."
        return true
    }

    // MARK: Running

    /// True when it worked. Nothing starts while something else runs.
    @discardableResult
    private func run(_ words: String, _ work: @escaping (String) async -> String?) async -> Bool {
        guard model.busy == nil, let folder else { return false }
        model.busy = words
        model.problem = nil
        let started = Date()
        let problem = await work(folder)
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        Log.git.info("source control ok=\(problem == nil, privacy: .public) ms=\(ms, privacy: .public)")
        model.busy = nil
        if folder == self.folder { model.problem = problem.map(VisibleText.show) }
        await refresh()
        onChanged()
        return problem == nil
    }
}
