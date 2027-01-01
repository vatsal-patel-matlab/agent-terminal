import AgentCore
import AppKit

/// The one thing that zen mode shows beside its agent: that other agents wait for an answer.
@MainActor
final class ZenNoticeButton: NSButton, Themed {
    static let margin: CGFloat = 20
    var onPress: () -> Void = {}

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isHidden = true
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = Theme.controlRadius
        layer?.borderWidth = 1
        font = .systemFont(ofSize: 12, weight: .medium)
        imagePosition = .imageLeading
        imageHugsTitle = true
        target = self
        action = #selector(pressed)
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 20, height: 28)
    }

    /// Nil when nobody else waits. Spoken once, when it changes.
    func show(_ counter: AgentOverview.Counter?) {
        isHidden = counter == nil
        guard let text = counter?.spokenText, text != title else { return }
        title = text
        toolTip = "Go to the agent that needs you"
        setAccessibilityLabel("\(text). Go there")
        invalidateIntrinsicContentSize()
    }

    func applyTheme() {
        contentTintColor = Theme.statusPermission
        image = StatusMark(.waitingPermission)?.image(size: 14)
        layer?.backgroundColor = Theme.raised.cgColor
        layer?.borderColor = Theme.statusPermission.withAlphaComponent(0.5).cgColor
    }

    @objc private func pressed() { onPress() }
}
