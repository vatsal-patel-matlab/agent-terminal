import AgentCore
import AppKit

/// What a row shows about its pane, or about all panes of a closed project or task. Read at each refresh, never kept.
struct SidebarLook: Equatable {
    var status: AgentStatus
    var state: String
    /// How long it has been in this status.
    var time: String
    var queueCount: Int
    var queuePaused: Bool
}

struct SidebarActions {
    var lookOf: ([PaneID]) -> SidebarLook?
    /// Shows the pane and puts the cursor in its terminal.
    var open: (PaneID) -> Void
    var rename: (PaneID) -> Void
    var setGoal: (PaneID) -> Void
    var close: (PaneID) -> Void
    var canMove: (_ pane: PaneID, _ gap: Int, _ parent: SidebarModel.ID) -> Bool
    var move: (_ pane: PaneID, _ gap: Int, _ parent: SidebarModel.ID) -> Void
    var leave: () -> Void
    /// Once a second while it is on screen, for the times.
    var refresh: () -> Void
}

/// Projects, tasks and panes beside the terminals.
@MainActor
final class SidebarView: NSView, Themed {
    private static let pasteboardType = NSPasteboard.PasteboardType("dev.agentterminal.pane")

    var actions: SidebarActions?
    let resizeEdge = PanelResizeEdge()
    let outline = SidebarOutline()
    private let scrollView = NSScrollView()
    private var items: [SidebarModel.ID: SidebarItem] = [:]
    private var projects: [SidebarItem] = []
    private var closed: Set<SidebarModel.ID> = []
    private var focusedPane: PaneID?
    private var timer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let column = NSTableColumn(identifier: .init("pane"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = .clear
        outline.indentationPerLevel = 12
        outline.intercellSpacing = NSSize(width: 0, height: 1)
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(rowClicked)
        outline.onReturn = { [weak self] in self?.openSelected() }
        outline.onEscape = { [weak self] in self?.actions?.leave() }
        outline.registerForDraggedTypes([Self.pasteboardType])
        outline.setAccessibilityLabel("Workspace")
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
        scrollView.documentView = outline
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        [scrollView, resizeEdge].forEach(addSubview)
        isHidden = true
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit { timer?.invalidate() }

    func applyTheme() {
        for row in 0 ..< outline.numberOfRows { refreshRow(row) }
        outline.enumerateAvailableRowViews { view, _ in view.needsDisplay = true }
    }

    func applyDensity() {
        outline.noteHeightOfRows(withIndexesChanged: IndexSet(0 ..< outline.numberOfRows))
        applyTheme()
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        outline.sizeLastColumnToFit()
        resizeEdge.frame = NSRect(
            x: bounds.width - PanelResizeEdge.width, y: 0, width: PanelResizeEdge.width, height: bounds.height
        )
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.actions?.refresh() }
        }
    }

    override func viewDidHide() {
        super.viewDidHide()
        timer?.invalidate()
        timer = nil
    }

    /// Rows that stay keep their place, so a new status cannot interrupt a click or a drag.
    func show(_ model: SidebarModel, focused: PaneID) {
        focusedPane = focused
        let old = items
        items = [:]
        var changed = false
        func update(_ node: SidebarModel.Node) -> SidebarItem {
            let item = old[node.id] ?? SidebarItem(node)
            let children = node.children.map(update)
            changed = changed || item.children != children
            item.node = node
            item.children = children
            items[node.id] = item
            return item
        }
        let projects = model.projects.map(update)
        changed = changed || projects != self.projects
        self.projects = projects
        if changed {
            reload()
        } else {
            applyTheme()
        }
    }

    private func reload() {
        let selected = selectedItem
        outline.reloadData()
        projects.forEach(openUnlessClosed)
        if let id = selected?.node.id, let item = items[id] { select(item) }
        applyTheme()
    }

    private func openUnlessClosed(_ item: SidebarItem) {
        guard !item.children.isEmpty, !closed.contains(item.node.id) else { return }
        outline.expandItem(item)
        item.children.forEach(openUnlessClosed)
    }

    // MARK: Keyboard

    var hasKeyboard: Bool { window?.firstResponder === outline }

    /// Starts at the focused pane, or at the closed group that holds it.
    func takeKeyboard() {
        let row = (0 ..< outline.numberOfRows).first { item(at: $0).map(holdsFocus) == true }
        if let row, let item = item(at: row) { select(item) }
        window?.makeFirstResponder(outline)
    }

    private func select(_ item: SidebarItem) {
        let row = outline.row(forItem: item)
        guard row >= 0 else { return }
        outline.selectRowIndexes([row], byExtendingSelection: false)
        outline.scrollRowToVisible(row)
    }

    private func openSelected() {
        if let item = selectedItem { activate(item) }
    }

    // MARK: Rows

    private var selectedItem: SidebarItem? { item(at: outline.selectedRow) }

    private func item(at row: Int) -> SidebarItem? {
        row >= 0 ? outline.item(atRow: row) as? SidebarItem : nil
    }

    @objc private func rowClicked() {
        if let item = item(at: outline.clickedRow) { activate(item) }
    }

    private func activate(_ item: SidebarItem) {
        if let pane = item.node.pane {
            actions?.open(pane)
        } else if outline.isItemExpanded(item) {
            outline.collapseItem(item)
        } else {
            outline.expandItem(item)
        }
    }

    private func holdsFocus(_ item: SidebarItem) -> Bool {
        guard let focusedPane, item.node.panes.contains(focusedPane) else { return false }
        return item.node.pane != nil || !outline.isItemExpanded(item)
    }

    private func refreshRow(_ row: Int) {
        guard let item = item(at: row) else { return }
        let focused = holdsFocus(item)
        (outline.rowView(atRow: row, makeIfNecessary: false) as? SidebarRowView)?.isFocusedPane = focused
        if let cell = outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? SidebarCellView {
            show(item, in: cell, focused: focused)
        }
    }

    /// An open project or task has nothing of its own to tell. Its rows do.
    private func show(_ item: SidebarItem, in cell: SidebarCellView, focused: Bool) {
        let isOpen = item.node.pane == nil && outline.isItemExpanded(item)
        cell.update(
            title: item.node.title, kind: item.kind, count: item.node.panes.count,
            look: isOpen ? nil : actions?.lookOf(item.node.panes), focused: focused
        )
    }
}

extension SidebarView: NSOutlineViewDataSource, NSOutlineViewDelegate {
    private func children(of item: Any?) -> [SidebarItem] {
        item == nil ? projects : (item as? SidebarItem)?.children ?? []
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        children(of: item).count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !children(of: item).isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        let isPane = (item as? SidebarItem)?.node.pane != nil
        return isPane ? Density.current.sidebarPaneHeight : Density.current.sidebarGroupHeight
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = SidebarRowView()
        row.isFocusedPane = (item as? SidebarItem).map(holdsFocus) ?? false
        return row
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? SidebarItem else { return nil }
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = outlineView.makeView(withIdentifier: id, owner: nil) as? SidebarCellView ?? SidebarCellView()
        cell.identifier = id
        show(item, in: cell, focused: holdsFocus(item))
        return cell
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let item = notification.userInfo?["NSObject"] as? SidebarItem else { return }
        closed.insert(item.node.id)
        applyTheme()
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let item = notification.userInfo?["NSObject"] as? SidebarItem else { return }
        closed.remove(item.node.id)
        item.children.forEach(openUnlessClosed)
        applyTheme()
    }

    // MARK: Dragging

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let pane = (item as? SidebarItem)?.node.pane else { return nil }
        let writer = NSPasteboardItem()
        writer.setString(pane.rawValue.uuidString, forType: Self.pasteboardType)
        return writer
    }

    /// Over a row, the drop goes above it. Only places in the same project or task take it.
    func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int
    ) -> NSDragOperation {
        var parent = item as? SidebarItem, gap = index
        if index == NSOutlineViewDropOnItemIndex, let over = parent {
            parent = outlineView.parent(forItem: over) as? SidebarItem
            gap = parent?.children.firstIndex(of: over) ?? 0
            outlineView.setDropItem(parent, dropChildIndex: gap)
        }
        guard let pane = draggedPane(info), let parent, actions?.canMove(pane, gap, parent.node.id) == true else { return [] }
        return .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        guard let pane = draggedPane(info), let parent = item as? SidebarItem,
              actions?.canMove(pane, index, parent.node.id) == true
        else { return false }
        actions?.move(pane, index, parent.node.id)
        return true
    }

    /// Another app could put this type on the pasteboard, so only a drag that started here counts.
    private func draggedPane(_ info: NSDraggingInfo) -> PaneID? {
        guard info.draggingSource as? NSOutlineView === outline else { return nil }
        return info.draggingPasteboard.string(forType: Self.pasteboardType).flatMap(PaneID.init(uuidString:))
    }
}

extension SidebarView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
        guard let pane = item(at: row)?.node.pane else { return }
        add(TabMenuTitle.rename, to: menu) { $0.rename(pane) }
        add(TabMenuTitle.setGoal, to: menu) { $0.setGoal(pane) }
        menu.addItem(.separator())
        add(TabMenuTitle.close, to: menu) { $0.close(pane) }
    }

    private func add(_ title: String, to menu: NSMenu, run: @escaping (SidebarActions) -> Void) {
        let item = NSMenuItem(title: title, action: #selector(menuChosen), keyEquivalent: "")
        item.target = self
        item.representedObject = run
        menu.addItem(item)
    }

    @objc private func menuChosen(_ sender: NSMenuItem) {
        guard let actions, let run = sender.representedObject as? (SidebarActions) -> Void else { return }
        run(actions)
    }
}
