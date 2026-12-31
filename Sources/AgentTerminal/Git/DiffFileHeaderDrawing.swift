import AgentCore
import AppKit

/// The raised bar above the lines of one file.
@MainActor
enum DiffFileHeaderDrawing {
    static let height: CGFloat = 30
    static let tallHeight: CGFloat = 48

    private static let nameFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    private static let folderFont = NSFont.systemFont(ofSize: 12)
    private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    private static let letterFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
    private static let smallFont = NSFont.systemFont(ofSize: 12)
    private static let edge: CGFloat = 12
    private static let gap: CGFloat = 8
    private static let chevronWidth: CGFloat = 12
    private static let letterWidth: CGFloat = 12
    private static let shortestFolder: CGFloat = 24
    private static let openMark = chevron("chevron.down")
    private static let foldedMark = chevron("chevron.right")

    static func draw(_ header: DiffRowView.FileHeader, in box: NSRect) {
        // See-through, so the selection below it still shows.
        NSColor.white.withAlphaComponent(0.05).setFill()
        box.fill(using: .sourceOver)
        Theme.hairline.setFill()
        NSRect(x: 0, y: 0, width: box.width, height: 1).fill(using: .sourceOver)
        NSRect(x: 0, y: box.maxY - 1, width: box.width, height: 1).fill(using: .sourceOver)

        let subtitle = header.subtitle
        let title = NSRect(x: 0, y: subtitle == nil ? 0 : 2, width: box.width, height: height)
        if header.hasLines { drawChevron(folded: header.folded, in: title) }
        let pathStart = drawLetter(header.file.change, in: title)
        let pathEnd = header.hasLines ? drawCounts(header.file, in: title) : title.maxX - edge
        drawPath(header.file.path, in: NSRect(x: pathStart, y: title.minY, width: pathEnd - pathStart, height: height))
        guard let subtitle else { return }
        let line = NSRect(x: pathStart, y: 27, width: box.width - pathStart - edge, height: 16)
        DiffInk.draw(subtitle, font: smallFont, color: header.note == nil ? Theme.mutedText : Theme.statusPermission, in: line)
    }

    static func word(_ change: DiffFile.Change) -> String { kind(change).word }

    private static func chevron(_ symbol: String) -> NSImage? {
        let look = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [Theme.mutedText]))
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(look)
    }

    private static func drawChevron(folded: Bool, in box: NSRect) {
        guard let mark = folded ? foldedMark : openMark else { return }
        let size = mark.size
        let place = NSRect(
            x: edge + (chevronWidth - size.width) / 2, y: box.midY - size.height / 2, width: size.width, height: size.height
        )
        mark.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The letter that Git uses. Returns where the path starts.
    private static func drawLetter(_ change: DiffFile.Change, in box: NSRect) -> CGFloat {
        let place = NSRect(x: edge + chevronWidth + gap, y: box.minY, width: letterWidth, height: box.height)
        DiffInk.draw(letter(change), font: letterFont, color: ChangeLook.color(kind(change)), in: place, alignment: .center)
        return place.maxX + gap
    }

    private static func letter(_ change: DiffFile.Change) -> String { kind(change).letter }

    private static func kind(_ change: DiffFile.Change) -> ChangedFile.Change {
        switch change {
        case .added: return .added
        case .modified: return .modified
        case .deleted: return .deleted
        case .renamed: return .renamed
        }
    }

    /// Returns where the path must end.
    private static func drawCounts(_ file: DiffFile, in box: NSRect) -> CGFloat {
        var end = box.maxX - edge
        for (count, sign, color) in [(file.removed, "−", Theme.statusFailed), (file.added, "+", Theme.statusDone)] where count > 0 {
            let text = "\(sign)\(count)"
            let width = DiffInk.width(text, font: countFont)
            DiffInk.draw(text, font: countFont, color: color, in: NSRect(x: end - width, y: box.minY, width: width + 1, height: box.height))
            end -= width + gap
        }
        return end
    }

    /// The file name matters most, so the folder is cut first.
    private static func drawPath(_ path: String, in box: NSRect) {
        let name = (path as NSString).lastPathComponent
        let folder = String(path.dropLast(name.count))
        let nameWidth = DiffInk.width(name, font: nameFont) + 1
        let room = box.width - nameWidth
        var x = box.minX
        if !folder.isEmpty, room > shortestFolder {
            let width = min(room, DiffInk.width(folder, font: folderFont) + 1)
            let place = NSRect(x: x, y: box.minY, width: width, height: box.height)
            DiffInk.draw(folder, font: folderFont, color: Theme.mutedText, in: place, cut: .byTruncatingMiddle)
            x += width
        }
        let place = NSRect(x: x, y: box.minY, width: box.maxX - x, height: box.height)
        DiffInk.draw(name, font: nameFont, color: Theme.text, in: place, cut: .byTruncatingMiddle)
    }
}
