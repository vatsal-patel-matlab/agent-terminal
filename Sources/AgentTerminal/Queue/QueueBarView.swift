import AgentCore
import AppKit

/// The slim bar under the terminal. Shown only while the pane has queued prompts.
@MainActor
final class QueueBarView: HoverView {
    var onToggle: (() -> Void)?
    var onPause: (() -> Void)?
    var onResume: (() -> Void)?
    var onSendNow: (() -> Void)?
    var onSendAgain: (() -> Void)?
    var onRemoveFirst: (() -> Void)?

    private var isPaused = false
    private let summary = NSTextField(labelWithString: "")
    private let chevron = NSButton()
    private let action = BarLinkButton(title: "Pause")
    private let extra = BarLinkButton(title: "Send again")
    private let remove = BarLinkButton(title: "Remove")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer?.cornerRadius = 0
        chevron.isBordered = false
        chevron.imagePosition = .imageOnly
        chevron.target = self
        chevron.action = #selector(pressChevron)
        showExpanded(false)
        summary.font = .systemFont(ofSize: 11)
        summary.lineBreakMode = .byTruncatingTail
        action.target = self
        action.action = #selector(pressAction)
        extra.target = self
        extra.action = #selector(pressSendAgain)
        remove.target = self
        remove.action = #selector(pressRemove)
        [chevron, summary, action, extra, remove].forEach(addSubview)
        extra.isHidden = true
        remove.isHidden = true
    }

    override func appearanceDidChange() {
        summary.textColor = Theme.text
        [action, extra, remove].forEach { $0.isOnFill = isHovered || isPaused }
        chevron.contentTintColor = isHovered ? Theme.text : Theme.mutedText
        let paused = Theme.statusPermission.withAlphaComponent(isHovered ? 0.28 : 0.18)
        fadeBackground(to: isPaused ? paused : isHovered ? Theme.selectedTab : Theme.hover)
    }

    /// The list opens above the bar.
    private func showExpanded(_ expanded: Bool) {
        let label = expanded ? "Hide queued prompts" : "Show queued prompts"
        chevron.image = NSImage(systemSymbolName: expanded ? "chevron.down" : "chevron.up", accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        chevron.toolTip = label
        chevron.setAccessibilityLabel(label)
    }

    func update(_ queue: PromptQueue, expanded: Bool) {
        showExpanded(expanded)
        isHidden = queue.items.isEmpty
        let first = queue.items.first?.text ?? ""
        if queue.items.first?.maybeSent == true {
            summary.stringValue = "maybe sent  \(first)"
            extra.isHidden = false
            remove.isHidden = false
            action.isHidden = true
        } else if let reason = queue.pauseReason {
            summary.stringValue = reason
            action.title = "Resume"
            action.isEnabled = queue.canResume
            action.isHidden = false
            extra.isHidden = true
            remove.isHidden = true
        } else if queue.showsSendNow {
            summary.stringValue = "\(queue.items.count) next   \(first)"
            action.title = "Send now"
            action.isHidden = false
            extra.isHidden = true
            remove.isHidden = true
        } else {
            summary.stringValue = "\(queue.items.count) next   \(first)"
            action.title = "Pause"
            action.isEnabled = true
            action.isHidden = false
            extra.isHidden = true
            remove.isHidden = true
        }
        isPaused = queue.isPaused
        applyTheme()
        setAccessibilityLabel(queue.isPaused ? "queue paused" : "\(queue.items.count) prompts queued")
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let buttonWidth: CGFloat = 72
        action.frame = NSRect(x: bounds.width - buttonWidth - 8, y: 4, width: buttonWidth, height: 20)
        remove.frame = NSRect(x: bounds.width - buttonWidth - 8, y: 4, width: buttonWidth, height: 20)
        extra.frame = NSRect(x: remove.frame.minX - buttonWidth - 4, y: 4, width: buttonWidth, height: 20)
        let right = extra.isHidden ? action.frame.minX : extra.frame.minX
        chevron.frame = NSRect(x: 6, y: 6, width: 16, height: 16)
        summary.frame = NSRect(x: 26, y: 5, width: max(0, right - 32), height: 18)
    }

    override func mouseDown(with event: NSEvent) {
        onToggle?()
    }

    override func accessibilityPerformPress() -> Bool {
        onToggle?()
        return true
    }

    @objc private func pressChevron() { onToggle?() }

    @objc private func pressAction() {
        if action.title == "Resume" { onResume?() }
        else if action.title == "Send now" { onSendNow?() }
        else { onPause?() }
    }

    @objc private func pressSendAgain() { onSendAgain?() }
    @objc private func pressRemove() { onRemoveFirst?() }
}
