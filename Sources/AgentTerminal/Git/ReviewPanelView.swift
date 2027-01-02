import AgentCore
import AppKit
import Combine
import SwiftUI

/// The Changes page: files and commit first, then the lines of what is chosen, then the comments.
@MainActor
final class ReviewPanelView: NSView, Themed {
    var onScopeChange: ((ReviewScope) -> Void)?
    var onReload: (() -> Void)?
    var onClear: (() -> Void)?
    var onSend: (() -> Void)?
    var onAddComment: ((DiffCommentDraft, String) -> Void)?
    var onEscape: (() -> Void)?
    /// The open comment got text, or lost it.
    var onDraftChange: (() -> Void)?

    struct OpenComment {
        var draft: DiffCommentDraft
        var text: String
    }

    let diff = DiffTableView()
    private let source: SourceControlModel
    private let sourceView: NSHostingView<SourceControlView>
    private let sourceEdge = NSView()
    private var watching: AnyCancellable?
    private let bars = ReviewBarModel()
    private lazy var header = NSHostingView(rootView: headerBar(isNarrow: true))
    private lazy var footer = NSHostingView(rootView: footerBar(isNarrow: true))
    private let editor = CommentEditor()
    private var pending: DiffCommentDraft?
    private var isNarrow = true

    init(source: SourceControlModel, actions: SourceControlActions) {
        self.source = source
        sourceView = NSHostingView(rootView: SourceControlView(model: source, actions: actions))
        super.init(frame: .zero)
        wantsLayer = true
        header.sizingOptions = []
        sourceView.sizingOptions = []
        sourceEdge.wantsLayer = true
        // The model tells before it changes, and the height depends on what it is after.
        watching = source.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.needsLayout = true }
        footer.sizingOptions = []
        diff.onReload = { [weak self] in self?.onReload?() }
        diff.onShowAllChanges = { [weak self] in self?.choose(.allChanges) }
        diff.onEscape = { [weak self] in self?.escape() }
        diff.onComment = { [weak self] draft in self?.beginComment(draft) }
        editor.onCancel = { [weak self] in self?.cancelComment() }
        editor.onAdd = { [weak self] text in self?.finishComment(text) }
        editor.onWritingChange = { [weak self] in self?.onDraftChange?() }
        [sourceView, header, diff, footer, editor, sourceEdge].forEach(addSubview)
        setAccessibilityLabel("Changes")
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.surface(Theme.window).cgColor
        sourceEdge.layer?.backgroundColor = Theme.hairline.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(
        title: String, scope: ReviewScope, load: DiffLoad, commentCount: Int,
        sendTitle: String, sendEnabled: Bool, sendHint: String?
    ) {
        bars.title = title
        bars.load = load
        bars.commentCount = commentCount
        bars.sendTitle = sendTitle
        bars.sendEnabled = sendEnabled
        bars.sendHint = sendHint
        show(scope)
        needsLayout = true
    }

    var isCommenting: Bool { pending != nil }
    var hasOpenText: Bool { isCommenting && editor.canAdd }

    /// Nil when nothing is written.
    var openComment: OpenComment? {
        guard hasOpenText, let pending else { return nil }
        return OpenComment(draft: pending, text: editor.text)
    }

    /// Without taking the keyboard: it may be in the list of agents.
    func reopen(_ comment: OpenComment) {
        pending = comment.draft
        editor.begin(about: comment.draft, keepsText: false, takesFocus: false)
        editor.text = comment.text
        needsLayout = true
        onDraftChange?()
    }

    func showSent(_ words: String?) {
        guard bars.sentNotice != words else { return }
        bars.sentNotice = words
        needsLayout = true
    }

    private func headerBar(isNarrow: Bool) -> ReviewHeaderBar {
        ReviewHeaderBar(model: bars, isNarrow: isNarrow) { [weak self] in self?.choose($0) }
    }

    private func footerBar(isNarrow: Bool) -> ReviewFooterBar {
        ReviewFooterBar(
            model: bars, isNarrow: isNarrow,
            onClear: { [weak self] in self?.onClear?() }, onSend: { [weak self] in self?.onSend?() }
        )
    }

    /// Wide: files on the left, lines on the right. Narrow: files above the lines.
    override func layout() {
        super.layout()
        let isWide = bounds.width >= Self.wideWidth
        let list = isWide ? Self.listWidth : bounds.width
        let listHeight = isWide ? bounds.height : min(listHeight, (bounds.height * Self.largestListShare).rounded())
        sourceView.frame = NSRect(x: 0, y: bounds.height - listHeight, width: list, height: listHeight)
        sourceEdge.frame = isWide
            ? NSRect(x: list, y: 0, width: 1, height: bounds.height)
            : NSRect(x: 0, y: bounds.height - listHeight, width: bounds.width, height: 1)
        let left = isWide ? list + 1 : 0
        layoutDiff(in: NSRect(
            x: left, y: 0, width: max(0, bounds.width - left), height: isWide ? bounds.height : bounds.height - listHeight
        ))
    }

    private func layoutDiff(in box: NSRect) {
        updateWidthClass(box.width)
        let headerHeight = ReviewHeaderBar.height
        let editorHeight = editor.isHidden ? 0 : CommentEditor.height
        header.frame = NSRect(x: box.minX, y: box.height - headerHeight, width: box.width, height: headerHeight)
        footer.isHidden = !bars.showsFooter
        footer.frame = NSRect(x: box.minX, y: 0, width: box.width, height: footerHeight)
        editor.frame = NSRect(x: box.minX + 8, y: footerHeight + 8, width: max(0, box.width - 16), height: editorHeight)
        let bottom = editor.isHidden ? footerHeight : editor.frame.maxY + 8
        diff.frame = NSRect(x: box.minX, y: bottom, width: box.width, height: max(0, box.height - headerHeight - bottom))
    }

    private static let wideWidth: CGFloat = 780
    private static let listWidth: CGFloat = 320
    private static let largestListShare: CGFloat = 0.52
    private static let problemHeight: CGFloat = 70

    /// As high as its rows, so a short list leaves the room to the lines.
    private var listHeight: CGFloat {
        let sections = source.sections
        let rows = sections.reduce(0) { $0 + $1.files.count } + (source.showsCommits ? source.commits.count : 0)
        let heads = sections.count + (source.commits.isEmpty ? 0 : 1) + (source.changes.isEmpty ? 1 : 0) + (source.isAgentWorking ? 1 : 0)
        return SourceControlView.barHeight + (source.showsComposer ? SourceControlView.composerHeight : 0)
            + (source.problem == nil ? 0 : Self.problemHeight)
            + CGFloat(rows) * ChangeListView.rowHeight + CGFloat(heads) * ChangeListView.headHeight + 8
    }

    private var footerHeight: CGFloat {
        guard bars.showsFooter else { return 0 }
        let showsSendHint = bars.commentCount > 0 && bars.sendHint != nil
        return ReviewFooterBar.height + (showsSendHint ? ReviewFooterBar.hintHeight : 0)
    }

    private func updateWidthClass(_ width: CGFloat) {
        let narrow = width < DiffInk.narrowWidth
        guard narrow != isNarrow else { return }
        isNarrow = narrow
        header.rootView = headerBar(isNarrow: narrow)
        footer.rootView = footerBar(isNarrow: narrow)
    }

    func focusFiles() {
        // SwiftUI moves the keyboard only inside the view that has it already.
        window?.makeFirstResponder(sourceView)
        source.focusRequests += 1
    }

    /// From a click on a file or a commit.
    func choose(_ scope: ReviewScope) {
        guard scope != bars.scope else { return }
        show(scope)
        onScopeChange?(scope)
    }

    private func show(_ scope: ReviewScope) {
        bars.scope = scope
        diff.scope = scope
    }

    /// With a comment half written, this only moves it to the new lines.
    private func beginComment(_ draft: DiffCommentDraft) {
        let keepsText = isCommenting
        pending = draft
        editor.begin(about: draft, keepsText: keepsText)
        needsLayout = true
    }

    private func finishComment(_ text: String) {
        guard let pending else { return }
        onAddComment?(pending, text)
        cancelComment()
    }

    func cancelComment() {
        guard pending != nil else { return }
        pending = nil
        editor.isHidden = true
        diff.focus()
        needsLayout = true
        onDraftChange?()
    }

    private func escape() {
        if isCommenting {
            cancelComment()
            return
        }
        onEscape?()
    }
}
