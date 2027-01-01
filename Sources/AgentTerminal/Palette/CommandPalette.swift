import AgentCore
import AppKit
import SwiftUI

/// Finds and runs every command of the menus, goes to every open tab (⇧⌘P), and opens old Claude chats (⇧⌘F).
@MainActor
final class CommandPalette: NSObject {
    private static let recentKey = "paletteRecent"
    private static let loadingPoll = 0.3
    private static let size = NSSize(width: 680, height: 480)
    private static let recentShown = 4

    private let workspace: WorkspaceController
    private let defaults: UserDefaults
    private let model = PaletteModel()
    private let field = NSTextField()
    private let chats = ClaudeChatLibrary()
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
    func toggle(_ mode: PaletteMode = .everything) {
        if isOpen, mode == model.mode { close() } else { show(mode) }
    }

    private func show(_ mode: PaletteMode, query: String = "") {
        let panel = panel ?? makePanel()
        self.panel = panel
        if isOpen {
            // The commands are read while the terminal has the keyboard.
            close()
        }
        earlierWindow = NSApp.keyWindow ?? workspace.window
        model.mode = mode
        panel.title = mode.title
        field.placeholderString = mode.placeholder
        field.setAccessibilityLabel(mode.placeholder)
        model.shortcutsKeys = workspace.settings.shortcuts.shortcut(for: .shortcuts)?.symbols
        entries = mode == .chats ? [] : openTabs() + MenuCommands.entries(in: NSApp.mainMenu)
        hasRefreshedChats = false
        field.stringValue = query
        search()
        place(panel)
        isOpen = true
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (query as NSString).length, length: 0)
    }

    /// Keeps what is typed.
    private func change(to mode: PaletteMode) {
        guard mode != model.mode else { return }
        show(mode, query: field.stringValue)
    }

    private func showShortcuts() {
        close()
        DispatchQueue.main.async { [weak workspace] in workspace?.showShortcuts() }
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
        let query = field.stringValue
        let isSearching = query.contains { !$0.isWhitespace }
        let wantsChats = query.trimmingCharacters(in: .whitespaces).count >= model.mode.lettersForChats
        model.show(isSearching ? foundEntries(query) : sortedEntries(), chatsFollow: wantsChats)
        chatSearch?.cancel()
        guard wantsChats else { return }
        chatSearch = Task { [weak self] in
            while await self?.showChats(for: query) == true {
                try? await Task.sleep(for: .seconds(Self.loadingPoll))
            }
        }
    }

    private func foundEntries(_ query: String) -> [PaletteEntry] {
        PaletteSearch.ranked(entries.map(\.item), query: query, recent: recent).map { under("Best matches", entries[$0]) }
    }

    /// Before anything is typed: the last used ones, and then all of them in their groups.
    private func sortedEntries() -> [PaletteEntry] {
        let byKey = Dictionary(entries.map { ($0.item.key, $0) }, uniquingKeysWith: { first, _ in first })
        let used = recent.compactMap { byKey[$0] }.prefix(Self.recentShown)
        let usedKeys = Set(used.map(\.item.key))
        let rest = entries.filter { !usedKeys.contains($0.item.key) }
        let tabs = rest.filter { $0.look.group == nil }.map { under("Open tabs", $0) }
        let groups = CommandGroup.allCases.flatMap { group in
            rest.filter { $0.look.group == group }.map { under(group.rawValue, $0) }
        }
        return used.map { under("Recent", $0) } + tabs + groups
    }

    private func under(_ section: String, _ entry: PaletteEntry) -> PaletteEntry {
        var entry = entry
        entry.section = section
        return entry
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
                    path: ""
                ),
                shortcut: nil,
                look: CommandLook("bubble.left", nil, place.compactMap { $0 }.joined(separator: " · ")),
                section: field.stringValue.isEmpty ? "Recent chats" : "Chats", chat: chat,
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
                look: CommandLook("terminal", nil, (workspace.folder(of: pane) as NSString).abbreviatingWithTildeInPath),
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
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false
        )
        // Only the title bar is hidden. VoiceOver still reads the title, and macOS draws the round corners.
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isReleasedWhenClosed = false
        ThemedWindows.add(panel)
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.contentView = PaletteContentView(
            field: field, model: model, onRun: { [weak self] in self?.run($0) },
            onMode: { [weak self] in self?.change(to: $0) }, onShortcuts: { [weak self] in self?.showShortcuts() }
        )
        field.delegate = self
        return panel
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
        case #selector(NSResponder.insertTab(_:)): change(to: model.mode == .chats ? .everything : .chats)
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
        close()
        return true
    }
}
