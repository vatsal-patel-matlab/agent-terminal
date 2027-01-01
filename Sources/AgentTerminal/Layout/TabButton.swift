import AgentCore
import AppKit

@MainActor
protocol TabButtonDelegate: AnyObject {
    func tabButton(_ button: TabButton, didSelect paneID: PaneID)
    func tabButton(_ button: TabButton, didRequestClose paneID: PaneID)
    func tabButton(_ button: TabButton, didRename paneID: PaneID, title: String)
    func tabButton(_ button: TabButton, didDrag paneID: PaneID, to windowPoint: NSPoint)
    func tabButton(_ button: TabButton, didDrop paneID: PaneID, at windowPoint: NSPoint)
    func tabButton(_ button: TabButton, didRequestGoal paneID: PaneID)
}

/// One tab. Click selects, double-click renames, drag moves it.
@MainActor
final class TabButton: HoverView {
    private static let dragThreshold: CGFloat = 5

    weak var delegate: TabButtonDelegate?
    private let label = NSTextField(labelWithString: "")
    private let queueLabel = NSTextField(labelWithString: "")
    private let statusIcon = StatusIconView()
    private var item: TabItem?
    /// Kept from mouse down, because this view may show another tab before the drag ends.
    private var press: (paneID: PaneID, start: NSPoint, isDragging: Bool)?

    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close Tab", pointSize: 9) { [weak self] in
        guard let self, let item else { return }
        delegate?.tabButton(self, didRequestClose: item.paneID)
    }

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 12, weight: .medium)
        addSubview(statusIcon)
        addSubview(label)
        addSubview(queueLabel)
        addSubview(closeButton)
        queueLabel.font = .systemFont(ofSize: 11, weight: .medium)
        queueLabel.alignment = .right
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
    }

    func update(_ item: TabItem) {
        guard item != self.item else { return }
        let iconChanged = (self.item?.status == .noAgent) != (item.status == .noAgent)
        let justFinished = item.status == .done && self.item?.paneID == item.paneID && self.item?.status != .done
        self.item = item
        label.stringValue = item.title
        statusIcon.update(item.status)
        queueLabel.stringValue = item.queueCount > 0 ? "\(item.queueCount)" : ""
        queueLabel.isHidden = item.queueCount == 0
        let spoken = Self.spoken(
            title: item.title, state: item.status.displayText, queueCount: item.queueCount, queuePaused: item.queuePaused
        )
        toolTip = spoken
        setAccessibilityLabel(spoken)
        setAccessibilityValue(item.isFocused)
        applyTheme()
        if justFinished {
            DoneRing.pulse(layer)
        }
        if iconChanged {
            needsLayout = true
        }
    }

    static func spoken(title: String, state: String?, queueCount: Int, queuePaused: Bool) -> String {
        var spoken = title
        if let state { spoken += ", \(state)" }
        if queueCount > 0 { spoken += queuePaused ? ", queue paused" : ", \(queueCount) prompts queued" }
        return spoken
    }

    override func applyTheme() {
        appearanceDidChange()
        queueLabel.textColor = item?.queuePaused == true ? Theme.statusPermission : Theme.mutedText
        DoneRing.update(layer, status: item?.status ?? .noAgent, width: 1.5, otherwise: (.clear, 0))
    }

    override func appearanceDidChange() {
        let isFocused = item?.isFocused ?? false
        let isVisible = item?.isVisible ?? false
        fadeBackground(to: backgroundColor(isFocused: isFocused))
        label.textColor = isFocused || isVisible ? Theme.text : Theme.mutedText
        closeButton.isHidden = !(isFocused || isVisible || isHovered)
    }

    private func backgroundColor(isFocused: Bool) -> NSColor {
        if isFocused { return Theme.selectedTab }
        if let status = item?.status, status.isWaitingOrAsking, let mark = StatusMark(status) {
            return mark.color.withAlphaComponent(isHovered ? 0.22 : 0.14)
        }
        return isHovered ? Theme.hover : .clear
    }

    override func layout() {
        super.layout()
        let closeSize: CGFloat = 18
        closeButton.frame = NSRect(
            x: bounds.width - closeSize - 6, y: (bounds.height - closeSize) / 2,
            width: closeSize, height: closeSize
        )
        let hasIcon = item?.status != .noAgent && item != nil
        let iconSize = StatusIconView.size
        statusIcon.frame = NSRect(
            x: 10, y: (bounds.height - iconSize) / 2,
            width: iconSize, height: iconSize
        )
        statusIcon.isHidden = !hasIcon
        let labelX: CGFloat = hasIcon ? 30 : 10
        let queueWidth: CGFloat = queueLabel.isHidden ? 0 : 16
        queueLabel.frame = NSRect(
            x: closeButton.frame.minX - queueWidth - 2, y: (bounds.height - 16) / 2,
            width: queueWidth, height: 16
        )
        let labelHeight = label.intrinsicContentSize.height
        label.frame = NSRect(
            x: labelX, y: (bounds.height - labelHeight) / 2,
            width: max(0, queueLabel.frame.minX - labelX - 4), height: labelHeight
        )
    }

    /// The tab bar sits in the title bar, where dragging would otherwise move the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func rightMouseDown(with event: NSEvent) {
        guard let item else { return }
        let menu = NSMenu()
        let goal = NSMenuItem(title: "Set goal…", action: #selector(askGoal), keyEquivalent: "")
        goal.target = self
        menu.addItem(goal)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        _ = item
    }

    @objc private func askGoal() {
        guard let item else { return }
        delegate?.tabButton(self, didRequestGoal: item.paneID)
    }

    override func mouseDown(with event: NSEvent) {
        guard let item else { return }
        if event.clickCount == 2 {
            press = nil
            guard let title = Self.askForTitle(instead: item.title) else { return }
            delegate?.tabButton(self, didRename: item.paneID, title: title)
        } else {
            press = (item.paneID, event.locationInWindow, false)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let point = event.locationInWindow
        let distance = hypot(point.x - press.start.x, point.y - press.start.y)
        guard press.isDragging || distance >= Self.dragThreshold else { return }
        self.press?.isDragging = true
        delegate?.tabButton(self, didDrag: press.paneID, to: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press else { return }
        self.press = nil
        if press.isDragging {
            delegate?.tabButton(self, didDrop: press.paneID, at: event.locationInWindow)
        } else {
            delegate?.tabButton(self, didSelect: press.paneID)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard let item else { return false }
        delegate?.tabButton(self, didSelect: item.paneID)
        return true
    }

    /// Nil when the user cancels.
    static func askForTitle(instead title: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Rename Tab"
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.stringValue = title
        alert.accessoryView = input
        alert.window.initialFirstResponder = input
        return alert.runModal() == .alertFirstButtonReturn ? input.stringValue : nil
    }
}
