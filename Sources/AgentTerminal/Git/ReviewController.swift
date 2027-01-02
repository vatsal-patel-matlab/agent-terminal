import AgentCore
import AppKit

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
    /// Asked before comments are thrown away.
    var confirm: (SourceControlController.Question) async -> Bool = { _ in false }
    /// How long "Sent" stays in the bar.
    var noticeTime: () async -> Void = { try? await Task.sleep(for: .seconds(4)) }

    private(set) var worktree: String?
    private(set) var shown = DiffLoad()
    private(set) var comments: [String: [ReviewComment]] = [:]
    /// Half written comments of the worktrees that are not shown.
    private var parked: [String: ReviewPanelView.OpenComment] = [:]
    private var noticeNumber = 0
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
        panel.onClear = { [weak self] in Task { await self?.clearComments() } }
        panel.onDraftChange = { [weak self] in self?.refreshHeader() }
        confirm = { [weak panel] question in await Self.ask(question, over: panel?.window) }
        panel.onSend = { [weak self] in Task { await self?.sendComments() } }
        panel.onAddComment = { [weak self] draft, text in self?.addComment(draft, text: text) }
    }

    var commentCount: Int { comments.values.reduce(0) { $0 + $1.count } }

    func show(_ path: String) {
        guard path != worktree else { return refreshHeader() }
        // A comment belongs to the lines of one worktree, so it waits there.
        if let worktree { parked[worktree] = panel.openComment }
        worktree = path
        shown = DiffLoad()
        panel.cancelComment()
        panel.showSent(nil)
        if let waiting = parked.removeValue(forKey: path) { panel.reopen(waiting) }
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
        let hint = agents.isEmpty ? "Start Claude here to send comments"
            : panel.hasOpenText ? "Add or cancel the open comment first" : nil
        panel.update(
            title: name + target, scope: scope, load: shown, commentCount: count,
            sendTitle: agents.count == 1 && statusOf(agents[0]).isMidTurn ? "Add to queue" : "Send to Claude",
            sendEnabled: count > 0 && hint == nil,
            sendHint: hint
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
        guard let worktree, let list = comments[worktree], !list.isEmpty, !panel.hasOpenText else { return }
        let sent = Set(list.map(\.id))
        let message = await Self.message(for: list, in: worktree)
        if ReviewComments.tooLong(message) {
            onProblem("Send fewer comments at once")
            return
        }
        // Cleared or sent while the files were read.
        guard sent.isSubset(of: (comments[worktree] ?? []).map(\.id)) else { return }
        let agents = agentsIn(worktree)
        guard let pane = agents.count > 1 ? choosePane(agents) : agents.first else { return }
        // Asked first: taking the message changes the status.
        let isQueued = statusOf(pane).isMidTurn
        guard deliver(message, pane) else { return }
        remove(sent, from: worktree)
        sayItWasSent(isQueued ? "Added to the queue" : "Sent to Claude", in: worktree)
    }

    func clearComments() async {
        guard let worktree, let list = comments[worktree], !list.isEmpty else { return }
        let what = list.count == 1 ? "1 comment" : "\(list.count) comments"
        let question = SourceControlController.Question(
            text: "Clear \(what)?", detail: "Nothing is sent to Claude. This cannot be undone.", button: "Clear", destroys: true
        )
        let isYes = await confirm(question)
        // A closed sheet can leave the keyboard nowhere.
        if !panel.isCommenting { panel.diff.focus() }
        // Only what was counted in the question, also when another worktree is shown by now.
        if isYes { remove(Set(list.map(\.id)), from: worktree) }
    }

    private func remove(_ ids: Set<ReviewComment.ID>, from worktree: String) {
        comments[worktree]?.removeAll { ids.contains($0.id) }
        refreshHeader()
    }

    private func sayItWasSent(_ words: String, in sentIn: String) {
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        guard sentIn == worktree else { return }
        panel.showSent(words)
        noticeNumber += 1
        let number = noticeNumber
        Task {
            await noticeTime()
            if number == noticeNumber { panel.showSent(nil) }
        }
    }

    private static func ask(_ question: SourceControlController.Question, over window: NSWindow?) async -> Bool {
        guard let window else { return false }
        let alert = CloseConfirmation.question(
            question.text, detail: question.detail, button: question.button, destroys: question.destroys
        )
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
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
