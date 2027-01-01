import AgentCore
import AppKit

/// One project, task or pane. The outline needs the same object each time to know a row again.
final class SidebarItem: NSObject {
    enum Kind {
        case project, task, pane
    }

    var node: SidebarModel.Node
    var children: [SidebarItem] = []

    init(_ node: SidebarModel.Node) {
        self.node = node
    }

    var kind: Kind {
        switch node.id {
        case .project: return .project
        case .goal, .worktree: return .task
        case .pane: return .pane
        }
    }
}

/// Arrows move and open groups by themselves. A click never takes the keyboard from the terminal.
@MainActor
final class SidebarOutline: NSOutlineView {
    private static let returnKeys: Set<UInt16> = [36, 76]
    private static let escapeKey: UInt16 = 53

    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?

    override var acceptsFirstResponder: Bool {
        switch NSApp?.currentEvent?.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: return false
        default: return true
        }
    }

    override func keyDown(with event: NSEvent) {
        if Self.returnKeys.contains(event.keyCode) {
            onReturn?()
        } else if event.keyCode == Self.escapeKey {
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// The background of a row: filled for the focused pane, outlined where the keyboard is.
@MainActor
final class SidebarRowView: NSTableRowView {
    var isFocusedPane = false { didSet { if isFocusedPane != oldValue { needsDisplay = true } } }
    private var isHovered = false { didSet { needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    private var shape: NSBezierPath {
        NSBezierPath(
            roundedRect: bounds.insetBy(dx: 6, dy: 0.5), xRadius: Theme.controlRadius, yRadius: Theme.controlRadius
        )
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isFocusedPane || isHovered else { return }
        (isFocusedPane ? Theme.selectedTab : Theme.hover).setFill()
        shape.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isEmphasized else { return }
        Theme.accentText.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

/// Icon, title, queue and time. With two lines, the state is under the title.
@MainActor
final class SidebarCellView: NSTableCellView, Themed {
    private let statusIcon = StatusIconView()
    private let shellIcon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let stateLabel = NSTextField(labelWithString: "")
    private let queueLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private var kind = SidebarItem.Kind.pane
    private var focused = false
    private var look: SidebarLook?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        shellIcon.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        stateLabel.font = .systemFont(ofSize: 11)
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        queueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        [titleLabel, stateLabel].forEach { $0.lineBreakMode = .byTruncatingTail }
        [statusIcon, shellIcon, titleLabel, stateLabel, queueLabel, timeLabel].forEach(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func applyTheme() {
        titleLabel.textColor = focused || kind == .project ? Theme.text : Theme.mutedText
        stateLabel.textColor = look?.status.isWaitingOrAsking == true ? Theme.statusPermission : Theme.mutedText
        queueLabel.textColor = look?.queuePaused == true ? Theme.statusPermission : Theme.mutedText
        timeLabel.textColor = Theme.mutedText
        shellIcon.contentTintColor = Theme.mutedText
    }

    /// `look` is nil for an open group, where the rows under it say everything.
    func update(title: String, kind: SidebarItem.Kind, count: Int, look: SidebarLook?, focused: Bool) {
        self.kind = kind
        self.look = look
        self.focused = focused
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 12, weight: kind == .project ? .semibold : .medium)
        statusIcon.update(look?.status ?? .noAgent)
        stateLabel.stringValue = kind == .pane ? look?.state ?? "" : ""
        timeLabel.stringValue = look?.time ?? ""
        queueLabel.stringValue = queueText
        toolTip = title
        setAccessibilityLabel(spokenText(title: title, count: count))
        setAccessibilityValue(focused ? "focused" : "")
        applyTheme()
        needsLayout = true
    }

    private var isTwoLines: Bool { kind == .pane && Density.current.hasTwoLineRows }

    /// A paused queue has a sign of its own, not only another colour.
    private var queueText: String {
        guard let look, look.queueCount > 0 else { return "" }
        let count = look.queuePaused ? "‖ \(look.queueCount)" : "\(look.queueCount)"
        return isTwoLines ? "\(count) queued" : "+\(count)"
    }

    private func spokenText(title: String, count: Int) -> String {
        let tabs = count == 1 ? "1 tab" : "\(count) tabs"
        let state = [kind == .pane ? nil : tabs, look?.state, look?.time].compactMap { $0 }.filter { !$0.isEmpty }
        return TabButton.spoken(
            title: title, state: state.joined(separator: ", "),
            queueCount: look?.queueCount ?? 0, queuePaused: look?.queuePaused ?? false
        )
    }

    override func layout() {
        super.layout()
        let margin: CGFloat = 10, gap: CGFloat = 6, icon = StatusIconView.size
        let twoLines = isTwoLines
        let titleHeight = ceil(titleLabel.intrinsicContentSize.height), stateHeight = ceil(stateLabel.intrinsicContentSize.height)
        let middle = bounds.midY
        let titleY = twoLines ? middle - 1 : middle - titleHeight / 2
        let stateY = middle - stateHeight - 1
        let iconFrame = NSRect(x: 0, y: twoLines ? titleY + (titleHeight - icon) / 2 : middle - icon / 2, width: icon, height: icon)
        statusIcon.frame = iconFrame
        shellIcon.frame = iconFrame
        shellIcon.isHidden = kind != .pane || !statusIcon.isHidden
        let hasIcon = !statusIcon.isHidden || !shellIcon.isHidden
        let titleX = hasIcon ? icon + gap : 0

        var right = bounds.width - margin
        // A label cuts its last letter in a frame of exactly its own width.
        func placeAtRight(_ label: NSTextField, height: CGFloat, y: CGFloat) {
            let width = label.stringValue.isEmpty ? 0 : ceil(label.intrinsicContentSize.width) + 4
            label.frame = NSRect(x: right - width, y: y, width: width, height: height)
            if width > 0 { right -= width + gap }
        }
        let smallY = titleY + (titleHeight - stateHeight) / 2
        placeAtRight(timeLabel, height: stateHeight, y: smallY)
        if !twoLines { placeAtRight(queueLabel, height: stateHeight, y: smallY) }
        titleLabel.frame = NSRect(x: titleX, y: titleY, width: max(0, right - titleX), height: titleHeight)
        stateLabel.isHidden = !twoLines
        guard twoLines else { return }
        right = bounds.width - margin
        placeAtRight(queueLabel, height: stateHeight, y: stateY)
        stateLabel.frame = NSRect(x: titleX, y: stateY, width: max(0, right - titleX), height: stateHeight)
    }
}
