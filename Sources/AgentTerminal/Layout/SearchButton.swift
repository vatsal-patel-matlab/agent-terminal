import AgentCore
import AppKit

/// The visible way to the command palette, in the tab bar. Without it nobody would know that there is one.
@MainActor
final class SearchButton: HoverView {
    private static let wideWidth: CGFloat = 138
    private static let narrowWidth: CGFloat = 28
    private static let label = "Search commands, tabs and chats"
    private var shortcuts = ShortcutRules(changed: [:])

    var onPress: () -> Void = {}
    private let button = NSButton()

    var isWide = true {
        didSet { if isWide != oldValue { show() } }
    }
    var width: CGFloat { isWide ? Self.wideWidth : Self.narrowWidth }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        button.imageHugsTitle = true
        button.target = self
        button.action = #selector(pressed)
        button.autoresizingMask = [.width, .height]
        addSubview(button)
        applyTheme()
    }

    override func applyTheme() {
        layer?.borderColor = Theme.hairline.cgColor
        show()
    }

    func showShortcuts(_ shortcuts: ShortcutRules) {
        self.shortcuts = shortcuts
        show()
    }

    override func appearanceDidChange() {
        show()
    }

    private func show() {
        let label = shortcuts.hint(Self.label, for: .palette)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        let color = isHovered ? Theme.text : Theme.mutedText
        let title = NSMutableAttributedString(
            string: "  Search", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: color]
        )
        title.append(NSAttributedString(
            string: "    \(shortcuts.shortcut(for: .palette)?.symbols ?? "")", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: Theme.mutedText]
        ))
        button.attributedTitle = isWide ? title : NSAttributedString()
        button.imagePosition = isWide ? .imageLeading : .imageOnly
        button.contentTintColor = color
        layer?.borderWidth = isWide ? 1 : 0
        fadeBackground(to: isHovered ? Theme.selectedTab : isWide ? Theme.field : .clear)
    }

    @objc private func pressed() {
        onPress()
    }
}
