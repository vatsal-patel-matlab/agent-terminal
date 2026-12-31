import AppKit

/// Small editor for one review comment. Cmd+Return adds; Esc cancels.
@MainActor
final class CommentEditor: NSView, NSTextViewDelegate {
    var onAdd: ((String) -> Void)?
    var onCancel: (() -> Void)?

    private let scroll = NSScrollView()
    private let textView = CommentTextView()
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private let addButton = NSButton(title: "Add  ⌘⏎", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.window.cgColor
        layer?.borderColor = Theme.hairline.cgColor
        layer?.borderWidth = 1
        layer?.cornerRadius = Theme.controlRadius
        textView.delegate = self
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 12)
        textView.textColor = Theme.text
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.onEscape = { [weak self] in self?.onCancel?() }
        textView.onSubmit = { [weak self] in self?.addPressed() }
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        [cancelButton, addButton].forEach {
            $0.bezelStyle = .inline
            $0.isBordered = false
            $0.font = .systemFont(ofSize: 11, weight: .medium)
        }
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed)
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.setAccessibilityLabel("Cancel")
        addButton.target = self
        addButton.action = #selector(addPressed)
        addButton.keyEquivalent = "\r"
        addButton.keyEquivalentModifierMask = .command
        addButton.setAccessibilityLabel("Add comment")
        [scroll, cancelButton, addButton].forEach(addSubview)
        setAccessibilityLabel("Comment")
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var text: String { textView.string }

    func begin() {
        textView.string = ""
        isHidden = false
        window?.makeFirstResponder(textView)
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    override func layout() {
        super.layout()
        addButton.frame = NSRect(x: bounds.width - 78, y: 6, width: 70, height: 20)
        cancelButton.frame = NSRect(x: addButton.frame.minX - 64, y: 6, width: 60, height: 20)
        scroll.frame = NSRect(x: 8, y: 30, width: max(0, bounds.width - 16), height: max(0, bounds.height - 36))
        textView.frame = scroll.bounds
    }

    @objc private func cancelPressed() { onCancel?() }

    @objc private func addPressed() {
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        onAdd?(body)
    }
}

@MainActor
private final class CommentTextView: NSTextView {
    var onEscape: (() -> Void)?
    var onSubmit: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 36, flags == .command {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }
}
