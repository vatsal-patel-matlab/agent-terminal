import AgentCore
import AppKit
import SwiftUI

/// Finds and runs every command of the menus, goes to every open tab (⇧⌘P), and opens old Claude chats (⇧⌘F).
@MainActor
final class CommandPalette: NSObject {
    enum Mode {
        case everything, chats

        var title: String { self == .chats ? "Search Chats" : "Command Palette" }
        var placeholder: String { self == .chats ? "Search your Claude chats" : "Search commands, tabs and chats" }
        /// With fewer letters, almost every chat would be found.
        var lettersForChats: Int { self == .chats ? 0 : 3 }
    }

    private static let recentKey = "paletteRecent"
    private static let loadingPoll = 0.3
    private static let size = NSSize(width: 620, height: 400)

    private let workspace: WorkspaceController
    private let defaults: UserDefaults
    private let model = PaletteModel()
    private let field = NSTextField()
    private let chats = ClaudeChatLibrary()
    private var mode = Mode.everything
    private var chatSearch: Task<Void, Never>?
    /// Once for each opening of the palette, and only when chats are searched.
    private var hasRefreshedChats = false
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

    /// The shortcut of the other mode changes the open palette to it.
    func toggle(_ mode: Mode = .everything) {
        if isOpen, mode == self.mode { close() } else { show(mode) }
    }

    private func show(_ mode: Mode) {
        let panel = panel ?? makePanel()
        self.panel = panel
        if isOpen {
            // The commands are read while the terminal has the keyboard.
            close()
        }
        earlierWindow = NSApp.keyWindow ?? workspace.window
        self.mode = mode
        panel.title = mode.title
        field.placeholderString = mode.placeholder
        field.setAccessibilityLabel(mode.placeholder)
        entries = mode == .chats ? [] : openTabs() + MenuCommands.entries(in: NSApp.mainMenu)
        hasRefreshedChats = false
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
        chatSearch?.cancel()
        model.clear()
    }

    /// The keyboard goes back first, so Copy and Find act on the terminal and not on the search field.
    private func run(_ entry: PaletteEntry) {
        if entry.chat == nil {
            defaults.set(PaletteSearch.remembering(entry.item.key, in: recent), forKey: Self.recentKey)
        }
        close()
        DispatchQueue.main.async { entry.run() }
    }

    private func search() {
        let found = PaletteSearch.ranked(entries.map(\.item), query: field.stringValue, recent: recent)
        let query = field.stringValue
        let wantsChats = query.trimmingCharacters(in: .whitespaces).count >= mode.lettersForChats
        model.show(found.map { entries[$0] }, chatsFollow: wantsChats)
        chatSearch?.cancel()
        guard wantsChats else { return }
        chatSearch = Task { [weak self] in
            while await self?.showChats(for: query) == true {
                try? await Task.sleep(for: .seconds(Self.loadingPoll))
            }
        }
    }

    /// True when more chats are still being read, so that it is worth to search again.
    private func showChats(for query: String) async -> Bool {
        if !hasRefreshedChats {
            hasRefreshedChats = true
            workspace.accounts.refreshIfOld()
            await chats.refresh(accountFolders: workspace.accounts.all.map(\.folder))
        }
        // Asked first, so that the last chats are never missed.
        let isLoading = await chats.isLoading
        let found = await chats.search(query)
        guard !Task.isCancelled else { return false }
        model.showChats(chatEntries(found), isLoading: isLoading)
        return isLoading
    }

    private func chatEntries(_ found: [ClaudeChatMatch]) -> [PaletteEntry] {
        let folders = Array(Set(found.map(\.folder)))
        let accounts = workspace.accounts
        return found.map { chat in
            let account = accounts.all.count > 1 ? accounts.account(in: chat.accountFolder).name : nil
            let place = [
                ProjectName.shown(chat.folder, among: folders), chat.date.formatted(.relative(presentation: .named)), account,
            ]
            return PaletteEntry(
                item: PaletteItem(
                    key: "chat \(chat.accountFolder) \(chat.session)", title: chat.title,
                    path: place.compactMap { $0 }.joined(separator: " · ")
                ),
                shortcut: nil, chat: chat,
                run: { [weak workspace] in workspace?.openChat(chat) }
            )
        }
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
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = Theme.window
        panel.delegate = self
        setUpField()
        panel.contentView = makeContent()
        return panel
    }

    private func setUpField() {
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
