import AgentCore
import AppKit

/// The list of queued prompts, opened from the bar.
@MainActor
final class QueueListView: NSView {
    var onEdit: ((UUID) -> Void)?
    var onRemove: ((UUID) -> Void)?
    var onAdd: (() -> Void)?
    var onMove: ((UUID, Int) -> Void)?
    var onSelect: ((UUID) -> Void)?

    private var rows: [PromptQueue.Item] = []
    private var sendingFirst = false
    private var selected: UUID?
    private var dragID: UUID?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = Theme.window.cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var selectedID: UUID? { selected }

    func update(_ queue: PromptQueue) {
        rows = queue.items
        sendingFirst = queue.state == .sending
        if selected == nil || !rows.contains(where: { $0.id == selected }) {
            selected = rows.first?.id
        }
        rebuild()
        isHidden = false
    }

    var preferredHeight: CGFloat {
        CGFloat(rows.count) * 26 + 32
    }

    func moveSelection(by offset: Int) {
        guard let selected, let index = rows.firstIndex(where: { $0.id == selected }) else { return }
        let next = index + offset
        guard rows.indices.contains(next) else { return }
        self.selected = rows[next].id
        rebuild()
        onSelect?(rows[next].id)
    }

    private func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        for (index, item) in rows.enumerated() {
            addRow(item, index: index)
        }
        let add = NSButton(title: "+ Add prompt", target: self, action: #selector(addPressed))
        add.bezelStyle = .inline
        add.isBordered = false
        add.setAccessibilityLabel("Add prompt")
        add.frame = NSRect(x: 10, y: 6, width: 120, height: 20)
        addSubview(add)
    }

    private func addRow(_ item: PromptQueue.Item, index: Int) {
        let y = preferredHeight - CGFloat(index + 1) * 26 - 4
        let locked = sendingFirst && index == 0
        let mark = item.maybeSent ? "maybe sent  " : ""
        let label = NSTextField(labelWithString: "\(index + 1)  \(mark)\(item.text)")
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = item.id == selected ? Theme.text : Theme.mutedText
        label.frame = NSRect(x: 10, y: y, width: max(0, bounds.width - 120), height: 20)
        addSubview(label)
        if !locked {
            let edit = NSButton(title: "Edit", target: self, action: #selector(editPressed(_:)))
            edit.bezelStyle = .inline
            edit.isBordered = false
            edit.tag = index
            edit.frame = NSRect(x: bounds.width - 100, y: y, width: 44, height: 20)
            addSubview(edit)
            let close = NSButton(title: "x", target: self, action: #selector(removePressed(_:)))
            close.bezelStyle = .inline
            close.isBordered = false
            close.tag = index
            close.setAccessibilityLabel("Remove")
            close.frame = NSRect(x: bounds.width - 50, y: y, width: 24, height: 20)
            addSubview(close)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = rowIndex(at: point), rows.indices.contains(index) else { return }
        selected = rows[index].id
        dragID = (sendingFirst && index == 0) ? nil : rows[index].id
        rebuild()
        onSelect?(rows[index].id)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragID, let from = rows.firstIndex(where: { $0.id == dragID }) else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard let to = rowIndex(at: point), to != from else { return }
        onMove?(dragID, to > from ? 1 : -1)
    }

    override func mouseUp(with event: NSEvent) {
        dragID = nil
    }

    private func rowIndex(at point: NSPoint) -> Int? {
        let fromTop = preferredHeight - point.y - 4
        let index = Int(fromTop / 26)
        return rows.indices.contains(index) ? index : nil
    }

    @objc private func addPressed() { onAdd?() }

    @objc private func editPressed(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        onEdit?(rows[sender.tag].id)
    }

    @objc private func removePressed(_ sender: NSButton) {
        guard rows.indices.contains(sender.tag) else { return }
        onRemove?(rows[sender.tag].id)
    }
}
