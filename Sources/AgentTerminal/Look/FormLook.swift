import AppKit
import SwiftUI

/// The top of a sheet.
struct SheetTitle: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            Tile(symbol: symbol, tint: Theme.accentText)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(Theme.text))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Why the main button cannot be pressed, beside that button. Nil takes no room.
struct BlockedReason: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
        }
    }
}

extension View {
    /// The box around a text field of one line.
    func inputFace(height: CGFloat = 32) -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(Color(Theme.window), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(Theme.hairline)))
    }
}

/// A button in a slim bar: only its words, in the accent colour, with a quiet fill under the mouse.
final class BarLinkButton: NSButton {
    private static let padding = NSSize(width: 10, height: 4)
    /// The bar under the button has a fill, on which the accent colour is hard to read.
    var isOnFill = false {
        didSet { showWords(lit: false) }
    }

    private func showWords(lit: Bool) {
        contentTintColor = lit || isOnFill ? Theme.text : Theme.accentText
    }

    convenience init(title: String) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .inline
        isBordered = false
        font = .systemFont(ofSize: 11, weight: .medium)
        contentTintColor = Theme.accentText
        wantsLayer = true
        layer?.cornerRadius = Theme.controlRadius
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + Self.padding.width, height: size.height + Self.padding.height)
    }

    override func mouseEntered(with event: NSEvent) {
        guard isEnabled else { return }
        layer?.backgroundColor = Theme.selectedTab.cgColor
        showWords(lit: true)
    }

    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = nil
        showWords(lit: false)
    }

    override func viewDidHide() {
        super.viewDidHide()
        layer?.backgroundColor = nil
        showWords(lit: false)
    }
}
