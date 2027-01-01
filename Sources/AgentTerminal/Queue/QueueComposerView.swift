import AppKit

/// The field at the bottom of a pane. Return makes a new line; Esc and the close button keep the text.
@MainActor
final class QueueComposerView: NSView, NSTextViewDelegate, Themed {
    var onChange: ((String) -> Void)?
    var onClose: (() -> Void)?

    private let scroll = NSScrollView()
    private let textView = ComposerTextView()
    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close (Esc)", pointSize: 9) { [weak self] in
        self?.onClose?()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        textView.delegate = self
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 12)
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.onEscape = { [weak self] in self?.onClose?() }
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        addSubview(scroll)
        addSubview(closeButton)
        setAccessibilityLabel("Next prompt")
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.hover.cgColor
        textView.textColor = Theme.text
        textView.insertionPointColor = Theme.accentText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var text: String { textView.string }

    func setText(_ text: String) {
        if textView.string != text { textView.string = text }
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    override func layout() {
        super.layout()
        let closeSize: CGFloat = 20
        closeButton.frame = NSRect(
            x: bounds.width - closeSize - 8, y: bounds.height - closeSize - 6, width: closeSize, height: closeSize
        )
        scroll.frame = NSRect(
            x: 8, y: 6, width: max(0, closeButton.frame.minX - 12), height: max(0, bounds.height - 12)
        )
        textView.frame = scroll.bounds
    }

    func textDidChange(_ notification: Notification) {
        onChange?(textView.string)
    }
}

@MainActor
private final class ComposerTextView: NSTextView {
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}
