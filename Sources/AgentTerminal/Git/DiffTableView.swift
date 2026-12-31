import AgentCore
import AppKit

/// Unified diff in an NSTableView, so 50,000 lines stay fast.
@MainActor
final class DiffTableView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var onComment: ((DiffCommentDraft) -> Void)?
    var onEscape: (() -> Void)?
    var onReload: (() -> Void)?

    private let banner = NSButton(title: "Files changed. Reload", target: nil, action: nil)
    private let scroll = NSScrollView()
    private let table = DiffKeyTable()
    private var files: [DiffFile] = []
    private var rows: [DiffRow] = []
    private var folded: Set<String> = []
    private var tooLarge = false
    private var notes: [String: String] = [:]
    /// The two ends of the selection: where it started, and the end that Shift moves.
    private var anchor = 0
    private var lead = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        banner.bezelStyle = .inline
        banner.isBordered = false
        banner.font = .systemFont(ofSize: 11, weight: .medium)
        banner.contentTintColor = Theme.statusPermission
        banner.target = self
        banner.action = #selector(pressReload)
        banner.setAccessibilityLabel("Files changed. Reload")
        banner.isHidden = true
        table.headerView = nil
        table.backgroundColor = Theme.window
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.rowHeight = 18
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("diff"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickRow)
        table.onKey = { [weak self] event in self?.handle(event) ?? false }
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        addSubview(banner)
        addSubview(scroll)
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Diff")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Replaces the shown files. Folded files and the first visible file stay when possible.
    func show(_ load: DiffLoad, notes: [String: String], keepPlace: Bool) {
        let place = keepPlace ? firstVisiblePlace() : nil
        let known = keepPlace ? Set(files.map(\.path)) : []
        if !keepPlace { folded = [] }
        folded.formUnion(load.files.filter { $0.startsFolded && !known.contains($0.path) }.map(\.path))
        files = load.files
        tooLarge = load.tooLarge
        self.notes = notes
        banner.isHidden = true
        needsLayout = true
        rebuildRows()
        // The old selection would now be other lines, so a comment could go to the wrong place.
        table.deselectAll(nil)
        table.reloadData()
        anchor = 0
        lead = 0
        scroll(to: place)
    }

    func noteFilesChanged() {
        banner.isHidden = false
        needsLayout = true
    }

    func focus() {
        window?.makeFirstResponder(table)
    }

    override func layout() {
        super.layout()
        let bannerHeight: CGFloat = banner.isHidden ? 0 : 22
        banner.frame = NSRect(x: 8, y: bounds.height - bannerHeight, width: bounds.width - 16, height: bannerHeight)
        scroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - bannerHeight))
        table.tableColumns.first?.width = scroll.contentSize.width
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("DiffRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? DiffRowView) ?? DiffRowView()
        cell.identifier = id
        if rows.indices.contains(row) { cell.show(rows[row], files: files, folded: folded, notes: notes, tooLarge: tooLarge) }
        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.indices.contains(row) else { return 18 }
        switch rows[row] {
        case .file, .binary, .tooLarge: return 22
        case .hunk: return 18
        case .line: return 18
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        return isLine(row)
    }

    @objc private func pressReload() { onReload?() }

    @objc private func clickRow() {
        let row = table.clickedRow
        if isLine(row) {
            // Shift and click keeps the first end.
            if table.selectedRowIndexes.count == 1 { anchor = row }
            lead = row
            return
        }
        guard rows.indices.contains(row), case .file(let index) = rows[row], files.indices.contains(index) else { return }
        let path = files[index].path
        setFolded(!folded.contains(path), path: path)
    }

    private func rebuildRows() {
        rows = []
        if tooLarge {
            rows = files.indices.map { .file($0) }
            if !files.isEmpty { rows.append(.tooLarge) }
            return
        }
        for (fileIndex, file) in files.enumerated() {
            rows.append(.file(fileIndex))
            if file.isBinary {
                rows.append(.binary(fileIndex))
                continue
            }
            if folded.contains(file.path) { continue }
            for (hunkIndex, hunk) in file.hunks.enumerated() {
                rows.append(.hunk(fileIndex, hunkIndex))
                for lineIndex in hunk.lines.indices {
                    rows.append(.line(fileIndex, hunkIndex, lineIndex))
                }
            }
        }
    }

    private func firstVisiblePlace() -> DiffPlace? {
        let first = table.rows(in: scroll.contentView.bounds).location
        guard rows.indices.contains(first), let path = path(at: first), let file = fileRow(path) else { return nil }
        return DiffPlace(path: path, offset: first - file)
    }

    private func scroll(to place: DiffPlace?) {
        var row = 0
        if let place, let file = fileRow(place.path) { row = min(file + place.offset, rows.count - 1) }
        guard rows.indices.contains(row) else { return }
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY))
    }

    private func fileRow(_ path: String) -> Int? {
        rows.firstIndex { if case .file(let index) = $0 { return files[index].path == path }; return false }
    }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { onEscape?(); return true }
        if event.keyCode == 36 { commentSelection(); return true }
        if event.charactersIgnoringModifiers == "]" { jumpFile(1); return true }
        if event.charactersIgnoringModifiers == "[" { jumpFile(-1); return true }
        if event.keyCode == 123 { foldCurrent(true); return true }
        if event.keyCode == 124 { foldCurrent(false); return true }
        if event.keyCode == 126 { move(-1, extend: flags.contains(.shift)); return true }
        if event.keyCode == 125 { move(1, extend: flags.contains(.shift)); return true }
        return false
    }

    private func move(_ delta: Int, extend: Bool) {
        let isStart = table.selectedRowIndexes.isEmpty
        var target = isStart ? 0 : lead + delta
        while rows.indices.contains(target), !isLine(target), extend || !isFile(target) { target += delta }
        guard rows.indices.contains(target) else { return }
        select(from: extend && !isStart ? anchor : target, to: target)
    }

    private func select(from start: Int, to end: Int) {
        anchor = start
        lead = end
        let range = IndexSet(integersIn: min(start, end) ... max(start, end))
        table.selectRowIndexes(start == end ? range : range.filteredIndexSet(includeInteger: isLine), byExtendingSelection: false)
        table.scrollRowToVisible(end)
    }

    private func jumpFile(_ delta: Int) {
        let fileRows = rows.indices.filter(isFile)
        let next = delta > 0 ? fileRows.first { $0 > lead || table.selectedRowIndexes.isEmpty } : fileRows.last { $0 < lead }
        guard let target = next ?? (delta > 0 ? fileRows.first : fileRows.last) else { return }
        select(from: target, to: target)
    }

    private func foldCurrent(_ fold: Bool) {
        guard let path = path(at: table.selectedRowIndexes.isEmpty ? 0 : lead) else { return }
        setFolded(fold, path: path)
    }

    /// Stays at this file, so the same keys can open it again.
    private func setFolded(_ fold: Bool, path: String) {
        if fold { folded.insert(path) } else { folded.remove(path) }
        rebuildRows()
        table.deselectAll(nil)
        table.reloadData()
        if let row = fileRow(path) { select(from: row, to: row) }
    }

    private func commentSelection() {
        guard let draft = draftFromSelection() else { return }
        onComment?(draft)
    }

    private func draftFromSelection() -> DiffCommentDraft? {
        let selected = table.selectedRowIndexes.sorted()
        guard let first = selected.first, rows.indices.contains(first), case .line(let file, let hunk, _) = rows[first]
        else { return nil }
        guard files.indices.contains(file), files[file].hunks.indices.contains(hunk) else { return nil }
        let lines = selected.compactMap { row -> DiffLine? in
            guard rows.indices.contains(row), case .line(let f, let h, let l) = rows[row], f == file,
                  files[f].hunks.indices.contains(h), files[f].hunks[h].lines.indices.contains(l)
            else { return nil }
            return files[f].hunks[h].lines[l]
        }
        return DiffCommentDraft(path: files[file].path, lines: lines)
    }

    private func path(at row: Int) -> String? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .file(let i), .binary(let i), .hunk(let i, _), .line(let i, _, _): return files[i].path
        case .tooLarge: return nil
        }
    }

    private func isFile(_ row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        if case .file = rows[row] { return true }
        return false
    }

    private func isLine(_ row: Int) -> Bool {
        guard rows.indices.contains(row) else { return false }
        if case .line = rows[row] { return true }
        return false
    }
}
