import AgentCore
import AppKit

/// ⌘-click on a file name. SwiftTerm finds and underlines paths with a slash by itself and reports them as links.
/// What it does not see, such as `README.md:12`, is read from the line under the mouse.
extension AgentTerminalView {
    /// The mouse may move this much in a click. More is a selection.
    private static let clickSlop: CGFloat = 4

    override func mouseUp(with event: NSEvent) {
        clickedPaths = isCommandClick(event) ? pathsUnderMouse(event) : []
        super.mouseUp(with: event)
        // Still here when SwiftTerm found no link.
        if !clickedPaths.isEmpty { onOpenFile?(clickedPaths, false) }
        clickedPaths = []
    }

    /// True when the link was a file. Web links stay with SwiftTerm.
    func openIfFile(_ link: String) -> Bool {
        defer { clickedPaths = [] }
        guard case .file(let paths) = TerminalLink(link, thisHost: Self.hostName) else { return false }
        onOpenFile?(paths + (paths.isEmpty ? [] : clickedPaths), true)
        return true
    }

    private func isCommandClick(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), event.clickCount == 1, let mouseDownPoint else { return false }
        let point = event.locationInWindow
        return hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) < Self.clickSlop
    }

    /// SwiftTerm keeps this to itself, but its cursor is one cell high and, on a wide character, two cells wide.
    private var cellSize: NSSize {
        let cursor = caretFrame.size
        let roughWidth = bounds.width / CGFloat(max(1, getTerminal().cols))
        guard roughWidth > 0 else { return .zero }
        return NSSize(width: cursor.width / max(1, (cursor.width / roughWidth).rounded()), height: cursor.height)
    }

    private func pathsUnderMouse(_ event: NSEvent) -> [PathInText] {
        let point = convert(event.locationInWindow, from: nil)
        let cell = cellSize
        guard bounds.contains(point), cell.width > 0, cell.height > 0 else { return [] }
        let terminal = getTerminal()
        let column = Int(point.x / cell.width)
        var row = Int((bounds.height - point.y) / cell.height)
        guard column < terminal.cols, let line = terminal.getLine(row: row) else { return [] }

        var text = line.translateToString(skipNullCellsFollowingWide: true)
        var index = line.translateToString(endCol: column, skipNullCellsFollowingWide: true).count
        var nextRow = row + 1
        while terminal.getLine(row: row)?.isWrapped == true, let above = terminal.getLine(row: row - 1) {
            let start = above.translateToString(skipNullCellsFollowingWide: true)
            text = start + text
            index += start.count
            row -= 1
        }
        while let below = terminal.getLine(row: nextRow), below.isWrapped {
            text += below.translateToString(skipNullCellsFollowingWide: true)
            nextRow += 1
        }
        return PathInText.candidates(in: text.replacingOccurrences(of: "\0", with: " "), at: index)
    }

    /// Not `ProcessInfo.hostName`, which can wait for the network.
    private static let hostName: String = {
        var name = [CChar](repeating: 0, count: 256)
        return gethostname(&name, name.count - 1) == 0 ? String(cString: name) : ""
    }()
}
