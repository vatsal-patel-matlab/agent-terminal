import AppKit

/// A rounded view that knows when the mouse is over it.
@MainActor
class HoverView: NSView {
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

    func fadeBackground(to color: NSColor) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.allowsImplicitAnimation = true
            layer?.backgroundColor = color.cgColor
        }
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

    init(symbol: String, label: String, pointSize: CGFloat = 13, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .medium))
        button.contentTintColor = Theme.mutedText
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.target = self
        button.action = #selector(pressed)
        button.autoresizingMask = [.width, .height]
        addSubview(button)
    }

    override func appearanceDidChange() {
        fadeBackground(to: isHovered ? Theme.selectedTab : .clear)
        button.contentTintColor = isHovered ? Theme.text : Theme.mutedText
    }

    @objc private func pressed() {
        onPress()
    }
}
