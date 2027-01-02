import AppKit

/// A rounded view that knows when the mouse is over it.
@MainActor
class HoverView: NSView, Themed {
    private(set) var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = Theme.controlRadius
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func appearanceDidChange() {}

    func applyTheme() { appearanceDidChange() }

    func fadeBackground(to color: NSColor) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.isAllowed ? 0.12 : 0
            context.allowsImplicitAnimation = true
            layer?.backgroundColor = color.cgColor
        }
    }

    /// A hidden view gets no exit event, and would come back looking hovered.
    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
        appearanceDidChange()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        appearanceDidChange()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        appearanceDidChange()
    }
}

/// Small icon button with a hover highlight, tooltip and accessibility label.
@MainActor
final class StripIconButton: HoverView {
    private let button = NSButton()
    private let onPress: () -> Void
    /// The tooltip, also for VoiceOver.
    var label: String { didSet { showLabel() } }
    var isEnabled = true {
        didSet {
            button.isEnabled = isEnabled
            alphaValue = isEnabled ? 1 : 0.4
            appearanceDidChange()
        }
    }

    init(symbol: String, label: String, pointSize: CGFloat = 13, onPress: @escaping () -> Void) {
        self.onPress = onPress
        self.label = label
        super.init(frame: .zero)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .medium))
        button.contentTintColor = Theme.mutedText
        button.target = self
        button.action = #selector(pressed)
        button.autoresizingMask = [.width, .height]
        addSubview(button)
        showLabel()
    }

    private func showLabel() {
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    override func appearanceDidChange() {
        let isLit = isHovered && isEnabled
        fadeBackground(to: isLit ? Theme.selectedTab : .clear)
        button.contentTintColor = isLit ? Theme.text : Theme.mutedText
    }

    @objc private func pressed() {
        onPress()
    }
}
