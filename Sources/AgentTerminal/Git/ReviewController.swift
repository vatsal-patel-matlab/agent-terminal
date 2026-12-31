import AgentCore
import Foundation

/// The review page: which worktree it shows, its diff, and the comments of every worktree.
@MainActor
final class ReviewController {
    let panel = ReviewPanelView()
    /// Panes with an agent in this folder.
    var agentsIn: (String) -> [PaneID] = { _ in [] }
    var statusOf: (PaneID) -> AgentStatus = { _ in .noAgent }
    var warningsFor: (String) -> [OverlapWarning] = { _ in [] }
    /// Asks which tab, when more than one agent works here.
    var choosePane: ([PaneID]) -> PaneID? = { $0.first }
    /// True when Claude or its queue took the message.
    var deliver: (String, PaneID) -> Bool = { _, _ in false }
    var onProblem: (String) -> Void = { _ in }

    private(set) var worktree: String?
    private(set) var shown = DiffLoad()
    private(set) var comments: [String: [ReviewComment]] = [:]
    private var scope = ReviewScope.allChanges
    private var loadNumber = 0
    private let loader: DiffLoader

    init(loader: DiffLoader) {
        self.loader = loader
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
        reload(keepPlace: false)
    }

    func reload(keepPlace: Bool) {
        Task { await load(keepPlace: keepPlace) }
    }

    func load(keepPlace: Bool) async {
        guard let worktree else { return }
        loadNumber += 1
        let number = loadNumber
        let loaded = await loader.load(worktree: worktree, scope: scope)
        // Another worktree or scope was chosen while Git was working.
        guard number == loadNumber else { return }
        shown = loaded
        panel.diff.show(loaded, notes: notes(for: worktree), keepPlace: keepPlace)
        refreshHeader()
    }

    /// Lines never jump under the mouse: a change only offers "Reload", unless nothing is shown yet.
    func checkForChanges() async {
        guard let worktree, shown.stamp != nil || shown.failed else { return }
        let number = loadNumber
        let stamp = await loader.stamp(worktree: worktree)
        guard number == loadNumber, let stamp, stamp != shown.stamp else { return }
        if shown.files.isEmpty {
            await load(keepPlace: false)
        } else {
            panel.diff.noteFilesChanged()
        }
    }

    func refreshHeader() {
        guard let worktree else { return }
        let agents = agentsIn(worktree)
        let count = comments[worktree]?.count ?? 0
        let name = shown.branch.map { GitBarText.displayBranch($0) } ?? (worktree as NSString).lastPathComponent
        let target = shown.target.map { $0 == shown.branch ? "" : " → \($0)" } ?? ""
        panel.update(
            title: name + target, scope: scope, load: shown, commentCount: count,
            sendTitle: agents.count == 1 && statusOf(agents[0]).isMidTurn ? "Add to queue" : "Send to Claude",
            sendEnabled: count > 0 && !agents.isEmpty,
            sendHint: agents.isEmpty ? "Open Claude in this worktree first" : nil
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
