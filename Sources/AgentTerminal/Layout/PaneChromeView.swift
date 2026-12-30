import AgentCore
import AppKit

@MainActor
protocol PaneChromeViewDelegate: AnyObject {
    func paneChromeViewDidClick(_ view: PaneChromeView)
    func paneChromeViewDidRequestClose(_ view: PaneChromeView)
}

/// The rounded card around one terminal.
/// Side by side, each card has a header, so it is clear which one its close button closes.
@MainActor
final class PaneChromeView: NSView {
    private static let headerHeight: CGFloat = 32
    private static let inset: CGFloat = 8

    let paneID: PaneID
    let contentView = NSView()
    weak var delegate: PaneChromeViewDelegate?
    private let isSplit: Bool
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusIcon = StatusIconView()
    private let borderView = ClickThroughView()
    private var status: AgentStatus = .noAgent

    private lazy var closeButton = StripIconButton(symbol: "xmark", label: "Close", pointSize: 9) { [weak self] in
        guard let self else { return }
        delegate?.paneChromeViewDidRequestClose(self)
    }

    init(paneID: PaneID, isSplit: Bool) {
        self.paneID = paneID
        self.isSplit = isSplit
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = Theme.terminal.cgColor
        layer?.cornerRadius = Theme.paneRadius
        layer?.masksToBounds = true

        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        borderView.wantsLayer = true
        borderView.layer?.cornerRadius = Theme.paneRadius
        borderView.layer?.borderWidth = 1
        addSubview(contentView)
        if isSplit {
            addSubview(statusIcon)
            addSubview(titleLabel)
            addSubview(closeButton)
        }
        addSubview(borderView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func update(title: String, focused: Bool, status: AgentStatus) {
        let iconChanged = (self.status == .noAgent) != (status == .noAgent)
        self.status = status
        titleLabel.stringValue = title
        titleLabel.textColor = focused ? Theme.text : Theme.mutedText
        statusIcon.update(status)
        borderView.layer?.borderColor = borderColor(focused: focused).cgColor
        if iconChanged {
            needsLayout = true
        }
    }

    private func borderColor(focused: Bool) -> NSColor {
        guard isSplit else { return Theme.hairline }
        if focused { return Theme.accent.withAlphaComponent(0.7) }
        if status.isWaitingOrAsking, let mark = StatusMark(status) {
            return mark.color.withAlphaComponent(0.5)
        }
        return Theme.hairline
    }

    override func layout() {
        super.layout()
        borderView.frame = bounds
        if isSplit {
            contentView.frame = NSRect(
                x: Self.inset,
                y: Self.inset,
                width: max(0, bounds.width - Self.inset * 2),
                height: max(0, bounds.height - Self.headerHeight - Self.inset)
            )
        } else {
            contentView.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        }
        guard isSplit else { return }
        let header = Self.headerHeight
        let closeSize: CGFloat = 20
        let middle = bounds.height - header / 2
        closeButton.frame = NSRect(
            x: bounds.width - closeSize - 8, y: middle - closeSize / 2, width: closeSize, height: closeSize
        )
        let hasIcon = status != .noAgent
        let iconSize = StatusIconView.size
        statusIcon.frame = NSRect(
            x: 14, y: middle - iconSize / 2, width: iconSize, height: iconSize
        )
        statusIcon.isHidden = !hasIcon
        let titleX: CGFloat = hasIcon ? 34 : 14
        let labelHeight = titleLabel.intrinsicContentSize.height
        titleLabel.frame = NSRect(
            x: titleX, y: middle - labelHeight / 2,
            width: max(0, closeButton.frame.minX - titleX - 8), height: labelHeight
        )
    }

    override func mouseDown(with event: NSEvent) {
        delegate?.paneChromeViewDidClick(self)
    }
}

/// Draws over the terminal without taking its clicks.
@MainActor
final class ClickThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
