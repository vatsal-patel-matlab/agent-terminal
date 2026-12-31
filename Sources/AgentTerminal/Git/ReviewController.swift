import AgentCore
import Foundation

/// The review page: which worktree it shows, its diff, and the comments of every worktree.
@MainActor
final class ReviewController {
    let panel: ReviewPanelView
    let source: SourceControlController
    /// Panes with an agent in this folder.
    var agentsIn: (String) -> [PaneID] = { _ in [] }
    var statusOf: (PaneID) -> AgentStatus = { _ in .noAgent }
    var baseOf: (String) -> DiffBase? = { _ in nil }
    var warningsFor: (String) -> [OverlapWarning] = { _ in [] }
    /// Asks which tab, when more than one agent works here.
    var choosePane: ([PaneID]) -> PaneID? = { $0.first }
    /// True when Claude or its queue took the message.
    var deliver: (String, PaneID) -> Bool = { _, _ in false }
    var onProblem: (String) -> Void = { _ in }

    private(set) var worktree: String?
    private(set) var shown = DiffLoad()
    private(set) var comments: [String: [ReviewComment]] = [:]
    private var scope = ReviewScope.notCommitted { didSet { source.model.selected = scope } }
    private var loadNumber = 0
    private let loader: DiffLoader

    init(loader: DiffLoader, source given: SourceControlController? = nil) {
        self.loader = loader
        let source = given ?? SourceControlController(maker: ChangeMaker(runner: .shared))
        self.source = source
        var actions = SourceControlActions()
        let relay = ActionRelay()
        actions.connect(to: source, relay: relay)
        panel = ReviewPanelView(source: source.model, actions: actions)
        relay.select = { [weak self] in self?.toggle($0) }
        relay.leave = { [weak self] in self?.panel.onEscape?() }
        relay.focusDiff = { [weak self] in self?.panel.diff.focus() }
        panel.diff.onHunk = { [weak self] hunk in Task { await self?.source.stage(hunk) } }
        source.model.selected = scope
        panel.onScopeChange = { [weak self] scope in
            self?.scope = scope
            self?.reload(keepPlace: false)
        }
        panel.onReload = { [weak self] in self?.reload(keepPlace: true) }
        panel.onClear = { [weak self] in self?.clearComments() }
        panel.onSend = { [weak self] in Task { await self?.sendComments() } }
        panel.onAddComment = { [weak self] draft, text in self?.addComment(draft, text: text) }
    }

    var commentCount: Int { comments.values.reduce(0) { $0 + $1.count } }

    func show(_ path: String) {
        guard path != worktree else { return refreshHeader() }
        worktree = path
        shown = DiffLoad()
        panel.cancelComment()
        panel.diff.show(shown, notes: [:], keepPlace: false)
        source.show(path)
        scope = .notCommitted
        refreshHeader()
        reload(keepPlace: false)
        Task { await self.showBranchWhenClean(path) }
    }

    /// Without open edits, the work of the branch is what there is to read.
    private func showBranchWhenClean(_ path: String) async {
        await source.refresh()
        guard path == worktree, scope == .notCommitted, source.model.status.kind == .ready, source.model.changes.isEmpty else { return }
        scope = .allChanges
        refreshHeader()
        await load(keepPlace: false)
    }

    /// A second click on the same row goes back to everything.
    private func toggle(_ wanted: ReviewScope) {
        let next = wanted == scope && wanted != .allChanges ? .notCommitted : wanted
        panel.choose(next)
    }

    /// After a write of our own: nobody has to be asked before the lines change.
    func sourceChanged() async {
        leaveMissingFile()
        await load(keepPlace: true)
    }

    /// The chosen file was staged, committed or discarded, so its row is somewhere else or gone.
    private func leaveMissingFile() {
        guard let file = scope.file, source.model.selectedItem == nil else { return }
        let elsewhere = source.model.items.first { $0.file.path == file }
        scope = elsewhere?.scope ?? .notCommitted
        refreshHeader()
    }

    func reload(keepPlace: Bool) {
        Task { await load(keepPlace: keepPlace) }
    }

    func load(keepPlace: Bool) async {
        guard let worktree else { return }
        loadNumber += 1
        let number = loadNumber
        let loaded = await loader.load(worktree: worktree, scope: scope, against: baseOf(worktree))
        // Another worktree or scope was chosen while Git was working.
        guard number == loadNumber else { return }
        shown = loaded
        panel.diff.show(loaded, notes: notes(for: worktree), keepPlace: keepPlace)
        refreshHeader()
    }

    /// Lines never jump under the mouse: a change only offers "Reload", unless nothing is shown yet.
    func checkForChanges() async {
        await source.refresh()
        guard let worktree, shown.stamp != nil || shown.failed else { return }
        if scope.file != nil, source.model.selectedItem == nil {
            leaveMissingFile()
            await load(keepPlace: false)
            return
        }
        let number = loadNumber
        let stamp = await loader.stamp(worktree: worktree, against: baseOf(worktree))
        guard number == loadNumber, let stamp, stamp != shown.stamp else { return }
        if shown.files.isEmpty {
            await load(keepPlace: false)
        } else {
            panel.diff.noteFilesChanged()
        }
    }

    func refreshHeader() {
        guard let worktree else { return }
        source.refreshAgents()
        let agents = agentsIn(worktree)
        let count = comments[worktree]?.count ?? 0
        let name = shown.branch.map { GitBarText.displayBranch($0) } ?? (worktree as NSString).lastPathComponent
        let target = shown.target.map { $0 == shown.branch ? "" : " → \($0)" } ?? ""
        panel.update(
            title: name + target, scope: scope, load: shown, commentCount: count,
            sendTitle: agents.count == 1 && statusOf(agents[0]).isMidTurn ? "Add to queue" : "Send to Claude",
            sendEnabled: count > 0 && !agents.isEmpty,
            sendHint: agents.isEmpty ? "Start Claude here to send comments" : nil
        )
    }

    func addComment(_ draft: DiffCommentDraft, text: String) {
        guard let worktree else { return }
        comments[worktree, default: []].append(ReviewComment(
            path: draft.path, startLine: draft.startLine, endLine: draft.endLine,
            side: draft.side, code: draft.code, body: text
        ))
        refreshHeader()
    }

    func sendComments() async {
        guard let worktree, let list = comments[worktree], !list.isEmpty else { return }
        let message = await Self.message(for: list, in: worktree)
        if ReviewComments.tooLong(message) {
            onProblem("Send fewer comments at once")
            return
        }
        let agents = agentsIn(worktree)
        guard let pane = agents.count > 1 ? choosePane(agents) : agents.first, deliver(message, pane) else { return }
        let sent = Set(list.map(\.id))
        comments[worktree]?.removeAll { sent.contains($0.id) }
        refreshHeader()
    }

    private func clearComments() {
        guard let worktree else { return }
        comments[worktree] = nil
        refreshHeader()
    }

    private func notes(for worktree: String) -> [String: String] {
        let warnings = warningsFor(worktree).compactMap { warning in warning.file.map { (VisibleText.show($0), warning.text) } }
        return Dictionary(warnings, uniquingKeysWith: { "\($0), \($1)" })
    }

    /// Reads the files as they are now, off the main thread.
    private nonisolated static func message(for comments: [ReviewComment], in worktree: String) async -> String {
        ReviewComments.message(comments: comments) { comment in
            // Removed lines come from a commit, which does not change.
            if comment.side == .old { return comment.code }
            let path = (worktree as NSString).appendingPathComponent(comment.path)
            let text = FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
            return text.map { ReviewComments.isStillThere(comment.code, in: $0) } == true ? comment.code : nil
        }
    }
}
