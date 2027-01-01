import AgentCore
import AppKit

/// Says how many panes focus mode hides. A click shows them again.
@MainActor
final class HiddenPanesButton: HoverView {
    private let button = NSButton(title: "", target: nil, action: nil)
    private let onPress: () -> Void

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        isHidden = true
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .medium))
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.target = self
        button.action = #selector(pressed)
        button.frame = bounds
        button.autoresizingMask = [.width, .height]
        addSubview(button)
        applyTheme()
    }

    func show(count: Int) {
        isHidden = count == 0
        button.title = "\(count) hidden"
        let text = count == 1 ? "1 pane is hidden. Show it again" : "\(count) panes are hidden. Show them again"
        button.toolTip = text
        button.setAccessibilityLabel(text)
    }

    var width: CGFloat { isHidden ? 0 : button.intrinsicContentSize.width + 12 }

    override func applyTheme() {
        button.contentTintColor = isHovered ? Theme.text : Theme.mutedText
        layer?.backgroundColor = (isHovered ? Theme.selectedTab : Theme.hover).cgColor
    }

    @objc private func pressed() { onPress() }
}
