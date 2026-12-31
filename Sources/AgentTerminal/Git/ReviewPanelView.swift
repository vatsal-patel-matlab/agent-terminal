import AgentCore
import AppKit

enum ReviewScope: String {
    case allChanges = "All changes"
    case notCommitted = "Not committed"
}

/// Review page: header, scope, diff, comments, send.
@MainActor
final class ReviewPanelView: NSView {
    var onScopeChange: ((ReviewScope) -> Void)?
    var onReload: (() -> Void)?
    var onClear: (() -> Void)?
    var onSend: (() -> Void)?
    var onAddComment: ((DiffCommentDraft, String) -> Void)?
    var onEscape: (() -> Void)?

    let diff = DiffTableView()
    private let header = NSTextField(labelWithString: "")
    private let counts = NSTextField(labelWithString: "")
    private let scopeButton = NSPopUpButton(frame: .zero, pullsDown: false)
    private let commentCount = NSTextField(labelWithString: "")
    private let sendHint = NSTextField(labelWithString: "")
    private let clearButton = NSButton(title: "Clear", target: nil, action: nil)
    private let sendButton = NSButton(title: "Send to Claude", target: nil, action: nil)
    private let editor = CommentEditor()
    private var pending: DiffCommentDraft?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.window.cgColor
        header.font = .systemFont(ofSize: 12, weight: .medium)
        header.textColor = Theme.text
        counts.font = .systemFont(ofSize: 11)
        counts.textColor = Theme.mutedText
        commentCount.font = .systemFont(ofSize: 11)
        commentCount.textColor = Theme.mutedText
        sendHint.font = .systemFont(ofSize: 11)
        sendHint.textColor = Theme.statusPermission
        sendHint.lineBreakMode = .byTruncatingTail
        scopeButton.font = .systemFont(ofSize: 11)
        scopeButton.addItems(withTitles: [ReviewScope.allChanges.rawValue, ReviewScope.notCommitted.rawValue])
        scopeButton.target = self
        scopeButton.action = #selector(scopeChanged)
        scopeButton.setAccessibilityLabel("Diff scope")
        [clearButton, sendButton].forEach {
            $0.bezelStyle = .inline
            $0.isBordered = false
            $0.font = .systemFont(ofSize: 11, weight: .medium)
        }
        clearButton.target = self
        clearButton.action = #selector(pressClear)
        clearButton.setAccessibilityLabel("Clear comments")
        sendButton.target = self
        sendButton.action = #selector(pressSend)
        sendButton.setAccessibilityLabel("Send to Claude")
        sendButton.contentTintColor = Theme.accent
        diff.onReload = { [weak self] in self?.onReload?() }
        diff.onEscape = { [weak self] in self?.escape() }
        diff.onComment = { [weak self] draft in self?.beginComment(draft) }
        editor.onCancel = { [weak self] in self?.cancelComment() }
        editor.onAdd = { [weak self] text in self?.finishComment(text) }
        [header, scopeButton, counts, diff, commentCount, sendHint, clearButton, sendButton, editor].forEach(addSubview)
        setAccessibilityLabel("Review")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(
        title: String, scope: ReviewScope, load: DiffLoad, commentCount: Int,
        sendTitle: String, sendEnabled: Bool, sendHint: String?
    ) {
        header.stringValue = title
        header.toolTip = title
        scopeButton.selectItem(withTitle: scope.rawValue)
        counts.stringValue = Self.counts(load)
        counts.textColor = load.failed ? Theme.statusFailed : Theme.mutedText
        self.commentCount.stringValue = commentCount == 1 ? "1 comment" : "\(commentCount) comments"
        clearButton.isEnabled = commentCount > 0
        sendButton.title = sendTitle
        sendButton.setAccessibilityLabel(sendTitle)
        sendButton.isEnabled = sendEnabled
        self.sendHint.stringValue = sendHint ?? ""
        self.sendHint.toolTip = sendHint
        self.sendHint.isHidden = sendHint == nil
        needsLayout = true
    }

    var isCommenting: Bool { pending != nil }

    private static func counts(_ load: DiffLoad) -> String {
        if load.failed { return "⚠  Git did not answer" }
        if load.stamp == nil { return "Loading…" }
        if load.files.isEmpty { return "No changes" }
        let files = load.files.count == 1 ? "1 file" : "\(load.files.count) files"
        if load.tooLarge { return "\(files), too large to show" }
        let added = load.files.reduce(0) { $0 + $1.added }
        let removed = load.files.reduce(0) { $0 + $1.removed }
        return "\(files)  +\(added) −\(removed)"
    }

    override func layout() {
        super.layout()
        header.frame = NSRect(x: 12, y: bounds.height - 26, width: max(0, bounds.width - 24), height: 18)
        scopeButton.frame = NSRect(x: bounds.width - 150, y: bounds.height - 50, width: 138, height: 22)
        counts.frame = NSRect(x: 12, y: bounds.height - 46, width: max(0, bounds.width - 174), height: 16)
        let footer: CGFloat = sendHint.stringValue.isEmpty ? 32 : 50
        let editorHeight: CGFloat = editor.isHidden ? 0 : 88
        editor.frame = NSRect(x: 8, y: footer, width: max(0, bounds.width - 16), height: editorHeight)
        diff.frame = NSRect(
            x: 0, y: footer + editorHeight,
            width: bounds.width, height: max(0, bounds.height - 52 - footer - editorHeight)
        )
        commentCount.frame = NSRect(x: 12, y: 8, width: 100, height: 16)
        sendButton.frame = NSRect(x: bounds.width - 120, y: 6, width: 112, height: 20)
        clearButton.frame = NSRect(x: sendButton.frame.minX - 56, y: 6, width: 50, height: 20)
        sendHint.frame = NSRect(x: 12, y: 28, width: max(0, bounds.width - 24), height: 16)
    }

    @objc private func scopeChanged() {
        let title = scopeButton.titleOfSelectedItem ?? ReviewScope.allChanges.rawValue
        onScopeChange?(ReviewScope(rawValue: title) ?? .allChanges)
    }

    @objc private func pressClear() { onClear?() }
    @objc private func pressSend() { onSend?() }

    private func beginComment(_ draft: DiffCommentDraft) {
        pending = draft
        editor.begin()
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
    }

    private func escape() {
        if isCommenting {
            cancelComment()
            return
        }
        onEscape?()
    }
}
