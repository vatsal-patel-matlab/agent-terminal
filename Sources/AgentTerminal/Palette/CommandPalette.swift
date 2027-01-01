import AgentCore
import AppKit
import SwiftUI

/// Finds and runs every command of the menus, and goes to every open tab (⇧⌘P).
@MainActor
final class CommandPalette: NSObject {
    private static let recentKey = "paletteRecent"
    private static let size = NSSize(width: 620, height: 400)

    private let workspace: WorkspaceController
    private let defaults: UserDefaults
    private let model = PaletteModel()
    private let field = NSTextField()
    private var panel: NSPanel?
    private var entries: [PaletteEntry] = []
    /// Had the keyboard before, and gets it back.
    private weak var earlierWindow: NSWindow?
    private var isOpen = false

    init(workspace: WorkspaceController, defaults: UserDefaults) {
        self.workspace = workspace
        self.defaults = defaults
        super.init()
    }

    func toggle() {
        if isOpen { close() } else { show() }
    }

    private func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        earlierWindow = NSApp.keyWindow ?? workspace.window
        entries = openTabs() + MenuCommands.entries(in: NSApp.mainMenu)
        field.stringValue = ""
        search()
        place(panel)
        isOpen = true
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    private func close() {
        hide()
        earlierWindow?.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        guard isOpen else { return }
        isOpen = false
        panel?.orderOut(nil)
        entries = []
        model.show([])
    }

    /// The keyboard goes back first, so Copy and Find act on the terminal and not on the search field.
    private func run(_ entry: PaletteEntry) {
        defaults.set(PaletteSearch.remembering(entry.item.key, in: recent), forKey: Self.recentKey)
        close()
        DispatchQueue.main.async { entry.run() }
    }

    private func search() {
        let found = PaletteSearch.ranked(entries.map(\.item), query: field.stringValue, recent: recent)
        model.show(found.map { entries[$0] })
    }

    private var recent: [String] { defaults.stringArray(forKey: Self.recentKey) ?? [] }

    private func openTabs() -> [PaletteEntry] {
        workspace.model.tabs.map { pane in
            PaletteEntry(
                // By id, because a title can say what the agent works on, and that does not belong on the disk.
                item: PaletteItem(key: "tab \(pane.rawValue)", title: workspace.model.title(of: pane), path: "Open Tab"),
                shortcut: nil,
                run: { [weak workspace] in workspace?.openPane(pane) }
            )
        }
    }

    private func move(_ delta: Int) {
        model.move(delta)
        // The keyboard stays in the field, so VoiceOver does not see the selection move.
        guard let panel, let entry = model.selectedEntry else { return }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: entry.spoken, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    // MARK: The window

    private func makePanel() -> NSPanel {
        let panel = PalettePanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        panel.title = "Command Palette"
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Theme.window
        panel.delegate = self
        setUpField()
        panel.contentView = makeContent()
        return panel
    }

    private func setUpField() {
        field.placeholderString = "Search commands and tabs"
        field.setAccessibilityLabel("Search commands and tabs")
        field.font = .systemFont(ofSize: 16)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
    }

    private func makeContent() -> NSView {
        let content = NSView()
        let line = NSBox()
        line.boxType = .separator
        let list = NSHostingView(rootView: PaletteListView(model: model) { [weak self] in self?.run($0) })
        // Otherwise a long list would make the window grow.
        list.sizingOptions = []
        for view in [field, line, list] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            field.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            line.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 10),
            line.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            list.topAnchor.constraint(equalTo: line.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        return content
    }

    /// In the upper part of the main window, which is where the user looks.
    private func place(_ panel: NSPanel) {
        panel.setContentSize(Self.size)
        guard let frame = workspace.window?.frame else { return panel.center() }
        panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.maxY - frame.height / 6))
    }
}

extension CommandPalette: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        close()
    }

    /// The user went somewhere else, so the keyboard stays there.
    func windowDidResignKey(_ notification: Notification) {
        hide()
    }
}

extension CommandPalette: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        search()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.insertNewline(_:)): model.selectedEntry.map(run)
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }
}

private final class PalettePanel: NSPanel {
    /// Otherwise the menu would close the terminal tab behind the palette.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command, event.charactersIgnoringModifiers == "w" else {
            return super.performKeyEquivalent(with: event)
        }
        performClose(nil)
        return true
    }
}
