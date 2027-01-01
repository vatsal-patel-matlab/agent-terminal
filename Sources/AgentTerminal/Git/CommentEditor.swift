import AppKit
import SwiftUI

/// Small editor for one review comment. Cmd+Return adds; Esc cancels.
@MainActor
final class CommentEditor: NSView, NSTextViewDelegate, Themed {
    static let height: CGFloat = 138
    var onAdd: ((String) -> Void)?
    var onCancel: (() -> Void)?

    private static let titleHeight: CGFloat = 32
    private static let buttonsHeight: CGFloat = 40
    private let title = NSTextField(labelWithString: "")
    private let placeholder = NSTextField(labelWithString: "What should Claude change here?")
    private let scroll = NSScrollView()
    private let textView = SubmitTextView()
    private lazy var buttons = NSHostingView(rootView: CommentButtons(
        onCancel: { [weak self] in self?.onCancel?() }, onAdd: { [weak self] in self?.add() }
    ))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.cornerRadius = Theme.paneRadius
        title.font = .systemFont(ofSize: 12, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        placeholder.font = .systemFont(ofSize: 13)
        placeholder.setAccessibilityElement(false)
        setUpTextView()
        buttons.sizingOptions = []
        [title, scroll, placeholder, buttons].forEach(addSubview)
        setAccessibilityLabel("Comment")
        isHidden = true
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.raised.cgColor
        layer?.borderColor = Theme.accentText.cgColor
        [title, placeholder].forEach { $0.textColor = Theme.mutedText }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func setUpTextView() {
        textView.delegate = self
        textView.setAccessibilityLabel("Comment")
        textView.onEscape = { [weak self] in self?.onCancel?() }
        textView.onSubmit = { [weak self] in self?.add() }
        textView.setUp(in: scroll)
    }

    func begin(about draft: DiffCommentDraft, keepsText: Bool) {
        let lines = draft.startLine == draft.endLine
            ? "line \(draft.startLine)" : "lines \(draft.startLine)–\(draft.endLine)"
        title.stringValue = "\((draft.path as NSString).lastPathComponent), \(draft.side == .old ? "removed " : "")\(lines)"
        title.toolTip = draft.path
        if !keepsText { textView.string = "" }
        showPlaceholder()
        isHidden = false
        window?.makeFirstResponder(textView)
    }

    func textDidChange(_ notification: Notification) { showPlaceholder() }

    private func showPlaceholder() { placeholder.isHidden = !textView.string.isEmpty }

    /// The same two keys when the cursor is not in the text.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        if SubmitTextView.isSubmit(event) {
            add()
            return true
        }
        if event.keyCode == SubmitTextView.escapeKey {
            onCancel?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width - 24)
        title.frame = NSRect(x: 11, y: bounds.height - 25, width: width, height: 16)
        buttons.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.buttonsHeight)
        let textHeight = max(0, bounds.height - Self.titleHeight - Self.buttonsHeight)
        scroll.frame = NSRect(x: 8, y: Self.buttonsHeight, width: max(0, bounds.width - 16), height: textHeight)
        textView.minSize = scroll.contentSize
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.setFrameSize(NSSize(width: scroll.contentSize.width, height: max(textView.frame.height, scroll.contentSize.height)))
        placeholder.frame = NSRect(x: 11, y: scroll.frame.maxY - 17, width: width, height: 17)
    }

    private func add() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        onAdd?(body)
    }
}

private struct CommentButtons: View {
    let onCancel: () -> Void
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            Button("Cancel  esc", action: onCancel)
                .buttonStyle(DashboardButtonStyle(kind: .quiet)).accessibilityLabel("Cancel")
            Button("Add comment  ⌘↩", action: onAdd)
                .buttonStyle(DashboardButtonStyle(kind: .accent)).accessibilityLabel("Add comment")
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
    }
}
