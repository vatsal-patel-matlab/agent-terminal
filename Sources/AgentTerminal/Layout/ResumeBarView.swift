import AppKit

/// A slim bar under a terminal: one line of text, and buttons on the right.
@MainActor
class PaneNoticeBar: NSView, Themed {
    static let height: CGFloat = 28

    let label: NSTextField
    private let buttons: [NSButton]

    init(text: String, buttons: [NSButton]) {
        label = NSTextField(labelWithString: text)
        self.buttons = buttons
        super.init(frame: .zero)
        wantsLayer = true
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        buttons.forEach { $0.styleAsBarLink() }
        addSubview(label)
        buttons.forEach(addSubview)
        applyTheme()
    }

    func applyTheme() {
        layer?.backgroundColor = Theme.hover.cgColor
        label.textColor = Theme.text
        buttons.forEach { $0.contentTintColor = Theme.accentText }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        var right = bounds.width - 8
        for button in buttons.reversed() {
            let size = button.intrinsicContentSize
            button.frame = NSRect(
                x: right - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height
            )
            right = button.frame.minX - 14
        }
        label.frame = NSRect(x: 10, y: 5, width: max(0, right - 10), height: 18)
    }
}

/// The bar under a terminal where Claude was open when the app closed.
@MainActor
final class ResumeBarView: PaneNoticeBar {
    /// True to resume, false to take the bar away.
    var onAnswer: ((Bool) -> Void)?
    private let resume = NSButton(title: "Resume Claude", target: nil, action: nil)
    private let dismiss = NSButton(title: "Dismiss", target: nil, action: nil)

    init() {
        super.init(text: "Claude was open in this tab.", buttons: [resume, dismiss])
        for button in [resume, dismiss] {
            button.target = self
            button.action = #selector(press(_:))
        }
        resume.setAccessibilityLabel("Resume the Claude conversation of this tab")
        dismiss.setAccessibilityLabel("Dismiss the offer to resume Claude")
        setAccessibilityLabel("Resume Claude")
    }

    override func applyTheme() {
        super.applyTheme()
        dismiss.contentTintColor = Theme.mutedText
    }

    @objc private func press(_ sender: NSButton) { onAnswer?(sender === resume) }
}
