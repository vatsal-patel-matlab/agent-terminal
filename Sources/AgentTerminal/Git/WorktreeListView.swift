import AgentCore
import AppKit

/// One worktree row the parent fills. The view never talks to Git or AgentStore.
struct WorktreeRowModel: Equatable {
    var id: String
    var title: String
    var branch: String?
    var isMain: Bool
    var state: WorktreeState
    var tabTitle: String?
    var commitsAhead: Int
    var changedCount: Int
    var conflictFiles: [String]
    var canMerge: Bool
    var canRemove: Bool
    var removeReason: String?
    var alsoChangedIn: String?
}

/// Lists the main folder and every worktree, with state word and icon.
@MainActor
final class WorktreeListView: NSView {
    var onReview: ((String) -> Void)?
    var onMerge: ((String) -> Void)?
    var onRemove: ((String) -> Void)?
    var onOpen: ((String) -> Void)?
    var onNewTask: (() -> Void)?

    private let scroll = NSScrollView()
    private let document = WorktreeDocument()
    private var rows: [WorktreeRowModel] = []
    private var shownWidth: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.window.cgColor
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.documentView = document
        addSubview(scroll)
        document.onReview = { [weak self] id in self?.onReview?(id) }
        document.onMerge = { [weak self] id in self?.onMerge?(id) }
        document.onRemove = { [weak self] id in self?.onRemove?(id) }
        document.onOpen = { [weak self] id in self?.onOpen?(id) }
        document.onNewTask = { [weak self] in self?.onNewTask?() }
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Worktrees")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// New buttons only for new content, so a click or the keyboard focus is never lost in between.
    func update(_ rows: [WorktreeRowModel]) {
        guard rows != self.rows else { return }
        self.rows = rows
        document.rows = rows
        shownWidth = 0
        needsLayout = true
    }

    func focus() {
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(document.buttons.first)
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        document.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(bounds.height, document.preferredHeight))
        guard shownWidth != bounds.width else { return }
        shownWidth = bounds.width
        document.rebuild()
    }
}

/// Tab reaches it, also when macOS leaves buttons out of keyboard navigation.
final class PanelButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
}

@MainActor
private final class WorktreeDocument: NSView {
    var rows: [WorktreeRowModel] = []
    var onReview: ((String) -> Void)?
    var onMerge: ((String) -> Void)?
    var onRemove: ((String) -> Void)?
    var onOpen: ((String) -> Void)?
    var onNewTask: (() -> Void)?

    var preferredHeight: CGFloat { CGFloat(rows.count) * 72 + 40 }

    override var isFlipped: Bool { true }

    var buttons: [PanelButton] { subviews.compactMap { $0 as? PanelButton } }

    func rebuild() {
        let focused = window?.firstResponder as? PanelButton
        defer {
            if let focused {
                window?.makeFirstResponder(buttons.first { $0.title == focused.title && $0.identifier == focused.identifier })
            }
        }
        subviews.forEach { $0.removeFromSuperview() }
        for (index, row) in rows.enumerated() {
            addRow(row, y: CGFloat(index) * 72)
        }
        let add = PanelButton(title: "+ New agent task    ⌘⇧N", target: self, action: #selector(newTask))
        add.bezelStyle = .inline
        add.isBordered = false
        add.font = .systemFont(ofSize: 11, weight: .medium)
        add.setAccessibilityLabel("New agent task")
        add.frame = NSRect(x: 10, y: CGFloat(rows.count) * 72 + 8, width: 200, height: 20)
        addSubview(add)
    }

    private func addRow(_ row: WorktreeRowModel, y: CGFloat) {
        let title = NSTextField(labelWithString: row.title)
        title.font = .systemFont(ofSize: 12, weight: .medium)
        title.textColor = Theme.text
        title.frame = NSRect(x: 12, y: y + 8, width: max(0, bounds.width - 140), height: 16)
        addSubview(title)
        let state = NSTextField(labelWithString: "\(Self.icon(row.state))  \(row.state.label)")
        state.font = .systemFont(ofSize: 11, weight: .medium)
        state.textColor = Self.color(row.state)
        state.alignment = .right
        state.frame = NSRect(x: bounds.width - 130, y: y + 8, width: 118, height: 16)
        addSubview(state)
        let tab = row.tabTitle ?? "No tab"
        let detail = row.isMain ? "\(tab)    \(row.changedCount) changed" : detailLine(row)
        let subtitle = NSTextField(labelWithString: detail)
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = Theme.mutedText
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.toolTip = detail
        subtitle.frame = NSRect(x: 12, y: y + 26, width: max(0, bounds.width - 24), height: 16)
        addSubview(subtitle)
        var x: CGFloat = 10
        if !row.isMain {
            x = addButton("Open", x: x, y: y + 46, id: row.id, name: row.title, action: #selector(openPressed(_:)))
            x = addButton("Review", x: x, y: y + 46, id: row.id, name: row.title, action: #selector(reviewPressed(_:)))
            if row.canMerge {
                x = addButton("Merge…", x: x, y: y + 46, id: row.id, name: row.title, action: #selector(mergePressed(_:)))
            }
            _ = addButton("Remove…", x: x, y: y + 46, id: row.id, name: row.title, action: #selector(removePressed(_:)))
            if let button = subviews.last as? NSButton {
                button.isEnabled = row.canRemove
                button.toolTip = row.removeReason
            }
        } else {
            _ = addButton("Review", x: x, y: y + 46, id: row.id, name: row.title, action: #selector(reviewPressed(_:)))
        }
        let line = NSView(frame: NSRect(x: 0, y: y + 71, width: bounds.width, height: 1))
        line.wantsLayer = true
        line.layer?.backgroundColor = Theme.hairline.cgColor
        addSubview(line)
    }

    private func detailLine(_ row: WorktreeRowModel) -> String {
        var parts = [row.tabTitle ?? "No tab"]
        if row.commitsAhead > 0 { parts.append(row.commitsAhead == 1 ? "1 commit" : "\(row.commitsAhead) commits") }
        if row.changedCount > 0 { parts.append("\(row.changedCount) changed") }
        if !row.conflictFiles.isEmpty { parts.append(row.conflictFiles.joined(separator: ", ")) }
        if let also = row.alsoChangedIn { parts.append(also) }
        if let reason = row.removeReason, !row.canRemove { parts.append(reason) }
        return parts.joined(separator: "    ")
    }

    @discardableResult
    private func addButton(_ title: String, x: CGFloat, y: CGFloat, id: String, name: String, action: Selector) -> CGFloat {
        let button = PanelButton(title: title, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.identifier = NSUserInterfaceItemIdentifier(id)
        button.setAccessibilityLabel("\(title) \(name)")
        let width = max(52, button.intrinsicContentSize.width + 8)
        button.frame = NSRect(x: x, y: y, width: width, height: 20)
        addSubview(button)
        return x + width + 4
    }

    @objc private func newTask() { onNewTask?() }
    @objc private func openPressed(_ sender: NSButton) { onOpen?(sender.identifier?.rawValue ?? "") }
    @objc private func reviewPressed(_ sender: NSButton) { onReview?(sender.identifier?.rawValue ?? "") }
    @objc private func mergePressed(_ sender: NSButton) { onMerge?(sender.identifier?.rawValue ?? "") }
    @objc private func removePressed(_ sender: NSButton) { onRemove?(sender.identifier?.rawValue ?? "") }

    private static func icon(_ state: WorktreeState) -> String {
        switch state {
        case .unknown: return "?"
        case .working: return "…"
        case .needsYou: return "!"
        case .conflict: return "⚠"
        case .notCommitted: return "●"
        case .ready: return "✓"
        case .nothingToMerge: return "–"
        }
    }

    private static func color(_ state: WorktreeState) -> NSColor {
        switch state {
        case .conflict, .needsYou: return Theme.statusPermission
        case .unknown: return Theme.statusFailed
        case .working, .notCommitted, .ready, .nothingToMerge: return Theme.mutedText
        }
    }
}
