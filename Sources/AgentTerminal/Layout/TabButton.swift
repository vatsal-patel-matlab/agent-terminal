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

/// The names that the menu of a tab and of a sidebar row share.
enum TabMenuTitle {
    static let rename = "Rename"
    static let setGoal = "Set goal…"
    static let close = "Close Tab"
}

/// One tab. Click selects, double-click renames in place, drag moves it.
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
    private var renaming: Renaming?

    var paneID: PaneID? { item?.paneID }
    /// The field that is typed in while the tab is renamed.
    var renameField: NSTextField? { renaming?.field }

    private struct Renaming {
        let original: String
        let field: NSTextField
        /// Had the keyboard before, which is the terminal.
        weak var previousResponder: NSView?
        let clickMonitor: Any?
    }

    private lazy var closeButton = StripIconButton(symbol: "xmark", label: TabMenuTitle.close, pointSize: 9) { [weak self] in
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
        // The name being typed belongs to the pane that was here before.
        if item.paneID != self.item?.paneID { endRename(keeping: false) }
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
        DoneRing.update(layer, status: item?.status ?? .noAgent, width: 1.5, otherwise: (.clear, 0))
    }

    override func appearanceDidChange() {
        let isFocused = item?.isFocused ?? false
        let isVisible = item?.isVisible ?? false
        fadeBackground(to: backgroundColor(isFocused: isFocused))
        // Muted words are hard to read on the stronger fills of a focused or waiting tab.
        let isStrong = isFocused || item?.status.isWaitingOrAsking == true
        label.textColor = isStrong || isVisible ? Theme.text : Theme.mutedText
        queueLabel.textColor = item?.queuePaused == true ? Theme.statusPermission : isStrong ? Theme.text : Theme.mutedText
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
        renaming?.field.frame = label.frame.insetBy(dx: -3, dy: -2)
    }

    /// The tab bar sits in the title bar, where dragging would otherwise move the window.
    override var mouseDownCanMoveWindow: Bool { false }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard item != nil else { return nil }
        let menu = NSMenu()
        let rename = NSMenuItem(title: TabMenuTitle.rename, action: #selector(beginRename), keyEquivalent: "")
        let goal = NSMenuItem(title: TabMenuTitle.setGoal, action: #selector(askGoal), keyEquivalent: "")
        let close = NSMenuItem(title: TabMenuTitle.close, action: #selector(closeTab), keyEquivalent: "")
        [rename, goal, .separator(), close].forEach {
            $0.target = self
            menu.addItem($0)
        }
        return menu
    }

    @objc private func askGoal() {
        guard let item else { return }
        delegate?.tabButton(self, didRequestGoal: item.paneID)
    }

    @objc private func closeTab() {
        guard let item else { return }
        delegate?.tabButton(self, didRequestClose: item.paneID)
    }

    override func mouseDown(with event: NSEvent) {
        guard let item else { return }
        if event.clickCount == 2 {
            press = nil
            beginRename()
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

    override func viewDidHide() {
        super.viewDidHide()
        endRename(keeping: true)
    }

    /// Before AppKit takes the keyboard away, which would keep the name.
    override func removeFromSuperview() {
        endRename(keeping: false)
        super.removeFromSuperview()
    }
}

// MARK: Renaming in the tab

extension TabButton: NSTextFieldDelegate {
    @objc func beginRename() {
        guard renaming == nil, let item else { return }
        let field = NSTextField(string: item.title)
        field.font = label.font
        field.textColor = Theme.text
        field.backgroundColor = Theme.window
        field.isBordered = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.wantsLayer = true
        field.layer?.cornerRadius = 4
        field.layer?.borderWidth = 1
        field.layer?.borderColor = Theme.accentText.cgColor
        field.setAccessibilityLabel("Tab name")
        field.delegate = self
        // A click on a view that takes no keyboard would leave the field open.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.keepNameIfClickedElsewhere(event) }
            return event
        }
        renaming = Renaming(
            original: item.title, field: field,
            previousResponder: window?.firstResponder as? NSView, clickMonitor: monitor
        )
        label.isHidden = true
        addSubview(field)
        needsLayout = true
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(field)
    }

    private func keepNameIfClickedElsewhere(_ event: NSEvent) {
        guard let field = renaming?.field else { return }
        if event.window === window, field.frame.contains(convert(event.locationInWindow, from: nil)) { return }
        endRename(keeping: true)
    }

    /// An empty or unchanged name renames nothing, so a newer terminal title is not overwritten.
    private func endRename(keeping: Bool, restoringKeyboard: Bool = true) {
        guard let renaming, let paneID = item?.paneID else { return }
        self.renaming = nil
        if let monitor = renaming.clickMonitor { NSEvent.removeMonitor(monitor) }
        let typed = renaming.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if restoringKeyboard, renaming.field.currentEditor() != nil {
            let previous = renaming.previousResponder
            window?.makeFirstResponder(previous?.window === window ? previous : nil)
        }
        renaming.field.removeFromSuperview()
        label.isHidden = false
        if keeping, !typed.isEmpty, typed != renaming.original {
            delegate?.tabButton(self, didRename: paneID, title: typed)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): endRename(keeping: true)
        case #selector(NSResponder.cancelOperation(_:)): endRename(keeping: false)
        default: return false
        }
        return true
    }

    /// Something else took the keyboard, so it stays there.
    func controlTextDidEndEditing(_ notification: Notification) {
        endRename(keeping: true, restoringKeyboard: false)
    }
}
