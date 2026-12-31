import AgentCore
import AppKit

/// A line of code: line numbers, a sign, and a soft colour behind it. Long lines go on in the next row.
enum DiffLineDrawing {
    static let rowHeight: CGFloat = 18
    static let actionWidth: CGFloat = 104
    private static let signFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let numberWidth: CGFloat = 38
    private static let signWidth: CGFloat = 20
    private static let endPadding: CGFloat = 8
    private static let tabColumns = 4
    /// A minified file has lines of a megabyte. Nobody reads past this.
    private static let longestText = 2000
    /// From here on, most letters take two columns.
    private static let firstWideLetter: UInt32 = 0x1100

    static func draw(_ line: DiffLine, mate: DiffLine?, in box: NSRect) {
        let gutter = gutterWidth(box.width)
        let look = look(line.kind)
        if let color = look.color {
            color.withAlphaComponent(0.10).setFill()
            box.fill(using: .sourceOver)
        }
        let first = NSRect(x: 0, y: 0, width: box.width, height: rowHeight)
        drawNumbers(line, color: look.color ?? Theme.mutedText, in: first)
        let sign = NSRect(x: gutter, y: 0, width: signWidth, height: rowHeight)
        DiffInk.draw(look.sign, font: signFont, color: look.color ?? Theme.mutedText, in: sign, alignment: .center)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byCharWrapping
        style.minimumLineHeight = rowHeight
        style.maximumLineHeight = rowHeight
        let text = shownText(line)
        let code = NSMutableAttributedString(string: text, attributes: [
            .font: DiffInk.codeFont, .foregroundColor: look.text, .paragraphStyle: style,
            // The text sits at the bottom of a tall line, so it is lifted to the middle.
            .baselineOffset: (rowHeight - ceil(DiffInk.codeFont.ascender - DiffInk.codeFont.descender)) / 2,
        ])
        if let color = look.color, let span = changedSpan(line, mate: mate, text: text) {
            code.addAttribute(.backgroundColor, value: color.withAlphaComponent(0.30), range: span)
        }
        let width = CGFloat(columns(box.width)) * DiffInk.codeLetterWidth + 1
        code.draw(with: NSRect(x: gutter + signWidth, y: 0, width: width, height: box.height), options: .usesLineFragmentOrigin)
    }

    static func drawHunk(_ text: String, action: String?, in box: NSRect) {
        let start = gutterWidth(box.width) + signWidth
        let end = action == nil ? endPadding : actionWidth
        let label = NSRect(x: start, y: 0, width: max(0, box.width - start - end), height: box.height)
        DiffInk.draw(text, font: .monospacedSystemFont(ofSize: 11, weight: .regular), color: Theme.mutedText, in: label)
        guard let action else { return }
        let place = NSRect(x: box.width - actionWidth, y: 0, width: actionWidth - endPadding, height: box.height)
        DiffInk.draw(action, font: .systemFont(ofSize: 11, weight: .medium), color: Theme.accentText, in: place, alignment: .right)
    }

    static func height(of line: DiffLine, width: CGFloat) -> CGFloat {
        let room = columns(width)
        // Most lines are short, and counting bytes is instant.
        guard line.text.utf8.count > room || line.text.utf8.contains(UInt8(ascii: "\t")) else { return rowHeight }
        let text = shownText(line)
        let needed = text.unicodeScalars.reduce(0) { $0 + ($1.value >= firstWideLetter ? 2 : 1) }
        // A wide letter that does not fit leaves one column empty.
        let usable = needed == text.utf8.count ? room : max(1, room - 1)
        return CGFloat(max(1, (needed + usable - 1) / usable)) * rowHeight
    }

    /// How many letters fit in one row.
    static func columns(_ width: CGFloat) -> Int {
        max(8, Int((width - gutterWidth(width) - signWidth - endPadding) / DiffInk.codeLetterWidth))
    }

    static func word(_ kind: DiffLine.Kind) -> String {
        switch kind {
        case .added: return "added"
        case .removed: return "removed"
        case .context: return "context"
        }
    }

    /// Tabs become spaces, so that the same letters are counted and drawn.
    static func shownText(_ line: DiffLine) -> String {
        let text = line.text.prefix(longestText)
        guard text.contains("\t") else { return String(text) }
        var result = ""
        var column = 0
        for letter in text {
            let count = letter == "\t" ? tabColumns - column % tabColumns : 1
            result += letter == "\t" ? String(repeating: " ", count: count) : String(letter)
            column += count
        }
        return result
    }

    private static func changedSpan(_ line: DiffLine, mate: DiffLine?, text: String) -> NSRange? {
        guard let mate else { return nil }
        let other = shownText(mate)
        let isOld = line.kind == .removed
        guard let span = ChangedSpan.find(old: isOld ? text : other, new: isOld ? other : text) else { return nil }
        let range = isOld ? span.old : span.new
        guard !range.isEmpty else { return nil }
        let start = text.index(text.startIndex, offsetBy: range.lowerBound)
        return NSRange(start ..< text.index(start, offsetBy: range.count), in: text)
    }

    private static func look(_ kind: DiffLine.Kind) -> (sign: String, color: NSColor?, text: NSColor) {
        switch kind {
        case .added: return ("+", Theme.statusDone, Theme.text)
        case .removed: return ("−", Theme.statusFailed, Theme.text)
        case .context: return ("", nil, Theme.codeText)
        }
    }

    private static func gutterWidth(_ width: CGFloat) -> CGFloat {
        width < DiffInk.narrowWidth ? numberWidth + 2 : numberWidth * 2 + 2
    }

    /// Narrow: one number, the new one when there is one.
    private static func drawNumbers(_ line: DiffLine, color: NSColor, in box: NSRect) {
        let numbers = box.width < DiffInk.narrowWidth ? [line.newNumber ?? line.oldNumber] : [line.oldNumber, line.newNumber]
        for (column, number) in numbers.enumerated() {
            guard let number else { continue }
            let place = NSRect(x: CGFloat(column) * numberWidth, y: 0, width: numberWidth, height: box.height)
            DiffInk.draw(String(number), font: numberFont, color: color, in: place, alignment: .right)
        }
    }
}
