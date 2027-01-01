import AgentCore
import AppKit

/// The slim bar under the terminal. Shown only while the pane has queued prompts.
@MainActor
final class QueueBarView: NSView, Themed {
    var onToggle: (() -> Void)?
    var onPause: (() -> Void)?
    var onResume: (() -> Void)?
    var onSendNow: (() -> Void)?
    var onSendAgain: (() -> Void)?
    var onRemoveFirst: (() -> Void)?

    private var isPaused = false
    private let summary = NSTextField(labelWithString: "")
    private let action = NSButton(title: "Pause", target: nil, action: nil)
    private let extra = NSButton(title: "Send again", target: nil, action: nil)
    private let remove = NSButton(title: "Remove", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        summary.font = .systemFont(ofSize: 11)
        summary.lineBreakMode = .byTruncatingTail
        [action, extra, remove].forEach { $0.styleAsBarLink() }
        action.target = self
        action.action = #selector(pressAction)
        extra.target = self
        extra.action = #selector(pressSendAgain)
        remove.target = self
        remove.action = #selector(pressRemove)
        [summary, action, extra, remove].forEach(addSubview)
        extra.isHidden = true
        remove.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func applyTheme() {
        summary.textColor = Theme.text
        layer?.backgroundColor = (isPaused ? Theme.statusPermission.withAlphaComponent(0.18) : Theme.hover).cgColor
    }

    func update(_ queue: PromptQueue) {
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
        summary.frame = NSRect(x: 10, y: 5, width: max(0, right - 16), height: 18)
    }

    override func mouseDown(with event: NSEvent) {
        onToggle?()
    }

    @objc private func pressAction() {
        if action.title == "Resume" { onResume?() }
        else if action.title == "Send now" { onSendNow?() }
        else { onPause?() }
    }

    @objc private func pressSendAgain() { onSendAgain?() }
    @objc private func pressRemove() { onRemoveFirst?() }
}
