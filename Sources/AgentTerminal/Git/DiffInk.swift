import AgentCore
import AppKit

/// Draws one line of text in the vertical middle of a box.
enum DiffInk {
    /// Below this width the diff leaves out what it can.
    static let narrowWidth: CGFloat = 560
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    /// Every letter of the code font is this wide.
    static let codeLetterWidth = ("0" as NSString).size(withAttributes: [.font: codeFont]).width

    static func draw(
        _ text: String, font: NSFont, color: NSColor, in box: NSRect,
        alignment: NSTextAlignment = .left, cut: NSLineBreakMode = .byTruncatingTail
    ) {
        guard box.width > 0 else { return }
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = cut
        style.tabStops = []
        style.defaultTabInterval = codeLetterWidth * 4
        let height = ceil(font.ascender - font.descender + font.leading)
        let line = NSRect(x: box.minX, y: box.minY + floor((box.height - height) / 2), width: box.width, height: height)
        (text as NSString).draw(in: line, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

