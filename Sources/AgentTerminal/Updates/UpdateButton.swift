import AppKit

/// At the top right: a small "what is new" icon, or a blue "Update" when there is a new version.
@MainActor
final class UpdateButton: NSButton {
    private(set) var offersUpdate = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = Theme.controlRadius
        font = .systemFont(ofSize: 12, weight: .medium)
        show(offersUpdate: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func show(offersUpdate: Bool) {
        self.offersUpdate = offersUpdate
        let label = offersUpdate ? "Update available. See what is new." : "What is new"
        image = NSImage(systemSymbolName: offersUpdate ? "arrow.down.circle.fill" : "sparkles", accessibilityDescription: nil)
        imagePosition = offersUpdate ? .imageLeading : .imageOnly
        title = offersUpdate ? "Update" : ""
        contentTintColor = offersUpdate ? .white : Theme.mutedText
        layer?.backgroundColor = (offersUpdate ? Theme.accent : NSColor.clear).cgColor
        toolTip = label
        setAccessibilityLabel(label)
    }

    func width(height: CGFloat) -> CGFloat { offersUpdate ? 84 : height }
}
