import AgentCore
import AppKit

@MainActor
final class DiffKeyTable: NSTableView {
    var onKey: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}

/// Draws the selection in our colour, with a bar at the left edge.
@MainActor
final class DiffSelectionRow: NSTableRowView, Themed {
    private static let barWidth: CGFloat = 3

    func applyTheme() { needsDisplay = true }

    override func drawSelection(in dirtyRect: NSRect) {
        Theme.selection.setFill()
        bounds.fill()
        Theme.accentText.setFill()
        NSRect(x: 0, y: 0, width: Self.barWidth, height: bounds.height).fill()
    }
}

/// One row of the diff. It draws itself, because layout per row is too slow for 50,000 lines.
@MainActor
final class DiffRowView: NSTableCellView, Themed {
    struct FileHeader {
        var file: DiffFile
        var folded: Bool
        var note: String?
        /// False when there is nothing to fold or count.
        var hasLines: Bool
    }

    private enum Content {
        case empty
        case file(FileHeader)
        case hunk(String, action: String?)
        case line(DiffLine, mate: DiffLine?)
        case message(String, isWarning: Bool)
    }

    private var content = Content.empty

    override var isFlipped: Bool { true }

    func applyTheme() { needsDisplay = true }

    static func height(of row: DiffRow?, in list: DiffRowList, hasSubtitle: Bool, width: CGFloat) -> CGFloat {
        switch row {
        case .file: return hasSubtitle ? DiffFileHeaderDrawing.tallHeight : DiffFileHeaderDrawing.height
        case .binary, .tooLarge: return 32
        case .hunk: return 24
        case .line(let file, let hunk, let line):
            return DiffLineDrawing.height(of: list.files[file].hunks[hunk].lines[line], width: width)
        case nil: return DiffLineDrawing.rowHeight
        }
    }

    func show(_ row: DiffRow, in list: DiffRowList, folded: Set<String>, notes: [String: String], tooLarge: Bool, hunkAction: String?) {
        switch row {
        case .file(let index):
            let file = list.files[index]
            showFile(FileHeader(
                file: file, folded: folded.contains(file.path), note: notes[file.path], hasLines: !tooLarge && !file.isBinary
            ))
        case .binary(let index):
            let size = list.files[index].byteSize.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }
            showMessage("Not a text file, " + (size ?? "size unknown"))
        case .hunk(let file, let hunk):
            let text = Self.place(of: list.files[file].hunks[hunk])
            let help = hunkAction.map { "Click \"\($0)\", or select a line in it and press S" }
            show(.hunk(text, action: hunkAction), spoken: text, toolTip: help)
        case .line(let file, let hunk, let index):
            let line = list.files[file].hunks[hunk].lines[index]
            show(.line(line, mate: list.mate(file: file, hunk: hunk, line: index)), spoken: "\(DiffLineDrawing.word(line.kind)) \(line.text)")
        case .tooLarge:
            showMessage("These changes are too large to show line by line", isWarning: true)
        }
    }

    private func show(_ content: Content, spoken: String, toolTip: String? = nil) {
        self.content = content
        self.toolTip = toolTip
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(spoken)
        needsLayout = true
        needsDisplay = true
    }

    private func showMessage(_ text: String, isWarning: Bool = false) {
        show(.message(text, isWarning: isWarning), spoken: text)
    }

    private func showFile(_ header: FileHeader) {
        let file = header.file
        var spoken = "\(DiffFileHeaderDrawing.word(file.change)) \(file.path)"
        if header.hasLines { spoken += ", \(file.added) added, \(file.removed) removed" }
        if let subtitle = header.subtitle { spoken += ", \(subtitle)" }
        if header.folded { spoken += ", folded" }
        show(.file(header), spoken: spoken, toolTip: ["\(DiffFileHeaderDrawing.word(file.change)): \(file.path)", header.subtitle].compactMap { $0 }.joined(separator: "\n"))
    }

    /// The function that Git found there, or the line.
    private static func place(of hunk: DiffHunk) -> String {
        let parts = hunk.header.components(separatedBy: "@@")
        let function = parts.count > 2 ? parts[2...].joined(separator: "@@").trimmingCharacters(in: .whitespaces) : ""
        if !function.isEmpty { return VisibleText.show(function) }
        return hunk.lines.first.flatMap { $0.newNumber ?? $0.oldNumber }.map { "Line \($0)" } ?? ""
    }

    override func draw(_ dirtyRect: NSRect) {
        switch content {
        case .empty: return
        case .file(let header): DiffFileHeaderDrawing.draw(header, in: bounds)
        case .hunk(let text, let action): DiffLineDrawing.drawHunk(text, action: action, in: bounds)
        case .line(let line, let mate): DiffLineDrawing.draw(line, mate: mate, in: bounds)
        case .message(let text, let isWarning):
            let color = isWarning ? Theme.statusPermission : Theme.mutedText
            DiffInk.draw(text, font: .systemFont(ofSize: 12), color: color, in: bounds.insetBy(dx: 28, dy: 0))
        }
    }
}

extension DiffRowView.FileHeader {
    var subtitle: String? { Self.subtitle(file: file, note: note) }

    static func subtitle(file: DiffFile, note: String?) -> String? {
        let old = file.change == .renamed ? file.oldPath.map { "Was \($0)" } : nil
        let parts = [old, note.map { "⚠ \($0)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "   ")
    }
}
