import AgentCore
import AppKit
import SwiftUI

/// Unified diff in an NSTableView, so 50,000 lines stay fast.
@MainActor
final class DiffTableView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var onComment: ((DiffCommentDraft) -> Void)?
    var onEscape: (() -> Void)?
    var onReload: (() -> Void)?
    var onShowAllChanges: (() -> Void)?
    /// A block, and the shown name of its file.
    var onHunk: ((DiffHunk) -> Void)?
    var scope = ReviewScope.notCommitted { didSet { showEmptyState() } }

    private static let bannerHeight: CGFloat = 40
    private lazy var banner = NSHostingView(rootView: DiffChangedBanner { [weak self] in self?.onReload?() })
    private let emptyState = NSHostingView(rootView: DiffEmptyView(state: .loading, onReload: {}, onShowAll: {}))
    private let scroll = NSScrollView()
    private let table = DiffKeyTable()
    private var rows = DiffRowList()
    private var load = DiffLoad()
    private var folded: Set<String> = []
    private var notes: [String: String] = [:]
    /// The two ends of the selection: where it started, and the end that Shift moves.
    private var anchor = 0
    private var lead = 0
    /// Letters per row. Lines wrap again only when this changes.
    private var columns = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        banner.isHidden = true
        setUpTable()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        banner.sizingOptions = []
        emptyState.sizingOptions = []
        [scroll, emptyState, banner].forEach(addSubview)
        showEmptyState()
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Diff")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func setUpTable() {
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.intercellSpacing = .zero
        table.usesAutomaticRowHeights = false
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("diff"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickRow)
        table.doubleAction = #selector(doubleClickRow)
        table.onKey = { [weak self] event in self?.handle(event) ?? false }
    }

    /// Replaces the shown files. Folded files and the first visible file stay when possible.
    func show(_ load: DiffLoad, notes: [String: String], keepPlace: Bool) {
        let place = keepPlace ? firstVisiblePlace() : nil
        let known = keepPlace ? Set(self.load.files.map(\.path)) : []
        if !keepPlace { folded = [] }
        folded.formUnion(load.files.filter { $0.startsFolded && !known.contains($0.path) }.map(\.path))
        self.load = load
        self.notes = notes
        banner.isHidden = true
        needsLayout = true
        rebuildRows()
        showEmptyState()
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
        let bannerHeight = banner.isHidden ? 0 : Self.bannerHeight
        banner.frame = NSRect(x: 0, y: bounds.height - bannerHeight, width: bounds.width, height: bannerHeight)
        scroll.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - bannerHeight))
        emptyState.frame = scroll.frame
        table.tableColumns.first?.width = scroll.contentSize.width
        let now = DiffLineDrawing.columns(scroll.contentSize.width)
        guard now != columns else { return }
        columns = now
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0 ..< table.numberOfRows))
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("DiffRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? DiffRowView) ?? DiffRowView()
        cell.identifier = id
        if let shown = rows[row] { cell.show(shown, in: rows, folded: folded, notes: notes, tooLarge: load.tooLarge, hunkAction: hunkAction) }
        return cell
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard rows.isFile(row), let file = rows.file(at: row) else {
            return DiffRowView.height(of: rows[row], in: rows, hasSubtitle: false, width: scroll.contentSize.width)
        }
        let subtitle = DiffRowView.FileHeader.subtitle(file: file, note: notes[file.path])
        return DiffRowView.height(of: rows[row], in: rows, hasSubtitle: subtitle != nil, width: scroll.contentSize.width)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("DiffSelection")
        let view = (tableView.makeView(withIdentifier: id, owner: self) as? DiffSelectionRow) ?? DiffSelectionRow()
        view.identifier = id
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        rows.isLine(row)
    }

    @objc private func clickRow() {
        let row = table.clickedRow
        if rows.isLine(row) {
            // Shift and click keeps the first end.
            if table.selectedRowIndexes.count == 1 { anchor = row }
            lead = row
            return
        }
        if case .hunk = rows[row], let event = NSApp.currentEvent,
           table.convert(event.locationInWindow, from: nil).x > table.bounds.width - DiffLineDrawing.actionWidth {
            useHunk(at: row)
            return
        }
        guard rows.isFile(row), let path = rows.file(at: row)?.path else { return }
        setFolded(!folded.contains(path), path: path)
    }

    @objc private func doubleClickRow() {
        guard rows.isLine(table.clickedRow) else {
            // Two quick clicks on a file are two clicks: open and close.
            clickRow()
            return
        }
        commentSelection()
    }

    private func showEmptyState() {
        let state = DiffEmptyView.State(load, scope: scope)
        emptyState.isHidden = state == nil
        guard let state else { return }
        emptyState.rootView = DiffEmptyView(
            state: state, onReload: { [weak self] in self?.onReload?() }, onShowAll: { [weak self] in self?.onShowAllChanges?() }
        )
    }

    private func rebuildRows() {
        rows = DiffRowList(files: load.files, folded: folded, tooLarge: load.tooLarge, showsEveryHunk: hunkAction != nil, hidesHeader: scope.file != nil)
    }

    /// A new, deleted or renamed file goes as a whole.
    private var hunkAction: String? {
        load.files.first?.change == .modified ? scope.hunkAction : nil
    }

    private func useHunk(at row: Int) {
        guard hunkAction != nil, let hunk = rows.hunk(at: row) else { return }
        onHunk?(hunk)
    }

    private func firstVisiblePlace() -> DiffPlace? {
        let first = table.rows(in: scroll.contentView.bounds).location
        guard let path = rows.file(at: first)?.path, let file = rows.fileRow(path) else { return nil }
        return DiffPlace(path: path, offset: first - file)
    }

    private func scroll(to place: DiffPlace?) {
        var row = 0
        if let place, let file = rows.fileRow(place.path) { row = min(file + place.offset, rows.rows.count - 1) }
        guard rows[row] != nil else { return }
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY))
    }

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { onEscape?(); return true }
        if event.keyCode == 36 { commentSelection(); return true }
        if event.charactersIgnoringModifiers == "]" { jumpFile(1); return true }
        if event.charactersIgnoringModifiers == "[" { jumpFile(-1); return true }
        if event.charactersIgnoringModifiers == "s", flags.isEmpty, !table.selectedRowIndexes.isEmpty { useHunk(at: lead); return true }
        if event.keyCode == 123 { foldCurrent(true); return true }
        if event.keyCode == 124 { foldCurrent(false); return true }
        if event.keyCode == 126 { move(-1, extend: flags.contains(.shift)); return true }
        if event.keyCode == 125 { move(1, extend: flags.contains(.shift)); return true }
        return false
    }

    private func move(_ delta: Int, extend: Bool) {
        let isStart = table.selectedRowIndexes.isEmpty
        var target = isStart ? 0 : lead + delta
        while rows[target] != nil, !rows.isLine(target), extend || !rows.isFile(target) { target += delta }
        guard rows[target] != nil else { return }
        select(from: extend && !isStart ? anchor : target, to: target)
    }

    private func select(from start: Int, to end: Int) {
        anchor = start
        lead = end
        let range = IndexSet(integersIn: min(start, end) ... max(start, end))
        table.selectRowIndexes(start == end ? range : range.filteredIndexSet(includeInteger: rows.isLine), byExtendingSelection: false)
        table.scrollRowToVisible(end)
    }

    private func jumpFile(_ delta: Int) {
        let fileRows = rows.rows.indices.filter(rows.isFile)
        let next = delta > 0 ? fileRows.first { $0 > lead || table.selectedRowIndexes.isEmpty } : fileRows.last { $0 < lead }
        guard let target = next ?? (delta > 0 ? fileRows.first : fileRows.last) else { return }
        select(from: target, to: target)
    }

    private func foldCurrent(_ fold: Bool) {
        guard let path = rows.file(at: table.selectedRowIndexes.isEmpty ? 0 : lead)?.path else { return }
        setFolded(fold, path: path)
    }

    /// Stays at this file, so the same keys can open it again.
    private func setFolded(_ fold: Bool, path: String) {
        guard scope.file == nil else { return }
        if fold { folded.insert(path) } else { folded.remove(path) }
        rebuildRows()
        table.deselectAll(nil)
        table.reloadData()
        if let row = rows.fileRow(path) { select(from: row, to: row) }
    }

    private func commentSelection() {
        guard let draft = rows.draft(from: table.selectedRowIndexes.sorted()) else { return }
        onComment?(draft)
    }
}
