import AppKit

@MainActor
final class AppMenuTarget: NSObject, NSMenuItemValidation, NSMenuDelegate {
    private let workspace: WorkspaceController
    private let claudeConnection: ClaudeConnection
    private let inbox: InboxPanel
    private let updatePopover: UpdatePopover
    private let palette: CommandPalette
    let accountMenu = NSMenu()
    let layoutMenu = NSMenu()
    let promptMenu = NSMenu()

    init(
        workspace: WorkspaceController, claudeConnection: ClaudeConnection, inbox: InboxPanel,
        updatePopover: UpdatePopover, palette: CommandPalette
    ) {
        self.workspace = workspace
        self.claudeConnection = claudeConnection
        self.inbox = inbox
        self.updatePopover = updatePopover
        self.palette = palette
        super.init()
        accountMenu.delegate = self
        layoutMenu.delegate = self
        promptMenu.delegate = self
    }

    /// macOS calls this each time a menu opens.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(connectClaude(_:)) {
            menuItem.title = workspace.accounts.needsUpdate ? "Update Claude Connection…" : AppMenu.connectTitle
        }
        if menuItem.action == #selector(openClaude(_:)) {
            menuItem.title = "Open \(workspace.accounts.chosen.name)"
        }
        if menuItem.action == #selector(resumeClaude(_:)) { return workspace.mayResumeFocusedPane }
        if menuItem.action == #selector(reopenClosedTab(_:)) { return workspace.mayReopenClosedTab }
        if menuItem.action == #selector(saveLayout(_:)) { return workspace.maySaveLayout }
        if menuItem.action == #selector(sendSavedPrompt(_:)) { return workspace.chosenAgent != nil }
        if menuItem.action == #selector(copyLastAnswer(_:)) { return workspace.lastAnswer != nil }
        if menuItem.action == #selector(continueAll(_:)) { return workspace.mayContinueAll }
        if menuItem.action == #selector(sendToSeveral(_:)) { return workspace.hasAgents }
        return true
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        switch menu {
        case layoutMenu:
            menu.items = savedItems(
                of: workspace.layouts, noun: "Layout", open: #selector(openLayout(_:)),
                save: #selector(saveLayout(_:)), delete: #selector(deleteLayout(_:))
            )
        case promptMenu:
            menu.items = savedItems(
                of: workspace.prompts, noun: "Prompt", open: #selector(sendSavedPrompt(_:)),
                save: #selector(savePrompt(_:)), delete: #selector(deletePrompt(_:))
            )
        default:
            menu.items = accountItems()
        }
    }

    private func accountItems() -> [NSMenuItem] {
        let accounts = workspace.accounts
        return accounts.all.map { account in
            let item = NSMenuItem(title: accounts.title(of: account), action: #selector(openClaudeAccount(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = account.folder
            item.state = account == accounts.chosen ? .on : .off
            return item
        }
    }

    /// The saved items by name, then save and delete. `noun` is "Layout" or "Prompt".
    private func savedItems<Item>(
        of library: SavedItemLibrary<Item>?, noun: String, open: Selector, save: Selector, delete: Selector
    ) -> [NSMenuItem] {
        let names = library?.all.map(\.name) ?? []
        var items = names.map { savedItem($0, name: $0, action: open) }
        if library?.isUnreadable == true {
            // Without an action it is only a line of text.
            items.append(NSMenuItem(title: "The saved \(noun.lowercased())s cannot be read", action: nil, keyEquivalent: ""))
        }
        if !items.isEmpty { items.append(.separator()) }
        items.append(savedItem("Save \(noun)…", name: nil, action: save))
        guard !names.isEmpty else { return items }
        let deleteMenu = NSMenu()
        deleteMenu.items = names.map { savedItem("Delete \($0)…", name: $0, action: delete) }
        return items + [AppMenu.submenuItem("Delete \(noun)", menu: deleteMenu)]
    }

    private func savedItem(_ title: String, name: String?, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = name
        return item
    }

    /// What is new since the last look is in the list the next time.
    func menuWillOpen(_ menu: NSMenu) {
        switch menu {
        case layoutMenu: workspace.layouts?.refresh()
        case promptMenu: workspace.prompts?.refresh()
        default: workspace.accounts.refreshIfOld()
        }
    }

    /// Otherwise macOS builds the list for every shortcut that is pressed.
    func menuHasKeyEquivalent(
        _ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool { false }

    @objc func openClaudeAccount(_ sender: NSMenuItem) {
        workspace.openClaude(workspace.accounts.account(in: sender.representedObject as? String))
    }

    @objc func openLayout(_ sender: NSMenuItem) { savedName(of: sender).map(workspace.openLayout) }
    @objc func deleteLayout(_ sender: NSMenuItem) { savedName(of: sender).map(workspace.deleteLayout) }
    @objc func saveLayout(_ sender: Any?) { workspace.presentSaveLayout() }
    @objc func sendSavedPrompt(_ sender: NSMenuItem) { savedName(of: sender).map(workspace.sendSavedPrompt) }
    @objc func deletePrompt(_ sender: NSMenuItem) { savedName(of: sender).map(workspace.deletePrompt) }
    @objc func savePrompt(_ sender: Any?) { workspace.presentSavePrompt() }
    @objc func copyLastAnswer(_ sender: Any?) { workspace.copyLastAnswer() }
    @objc func sendToSeveral(_ sender: Any?) { workspace.presentSendToSeveral() }
    private func savedName(of item: NSMenuItem) -> String? { item.representedObject as? String }

    @objc func resumeClaude(_ sender: Any?) { workspace.resumeClaude(in: workspace.model.focusedPane) }
    @objc func openClaude(_ sender: Any?) { workspace.openClaude(workspace.accounts.chosen) }
    @objc func newTab(_ sender: Any?) { workspace.newTab() }
    @objc func closeTab(_ sender: Any?) { workspace.closeFocusedTab() }
    @objc func reopenClosedTab(_ sender: Any?) { workspace.reopenClosedTab() }
    @objc func splitRight(_ sender: Any?) { workspace.splitRight() }
    @objc func splitDown(_ sender: Any?) { workspace.splitDown() }
    @objc func toggleBrowser(_ sender: Any?) { workspace.toggleBrowser() }
    @objc func showSettings(_ sender: Any?) { workspace.showSettings() }
    @objc func showShortcuts(_ sender: Any?) { workspace.showShortcuts() }
    @objc func focusLeft(_ sender: Any?) { workspace.moveFocus(direction: .left) }
    @objc func focusRight(_ sender: Any?) { workspace.moveFocus(direction: .right) }
    @objc func focusUp(_ sender: Any?) { workspace.moveFocus(direction: .up) }
    @objc func focusDown(_ sender: Any?) { workspace.moveFocus(direction: .down) }
    @objc func moveTabLeft(_ sender: Any?) { workspace.moveTabLeft() }
    @objc func moveTabRight(_ sender: Any?) { workspace.moveTabRight() }
    @objc func selectTab(_ sender: NSMenuItem) { workspace.selectTab(index: sender.tag - 1) }
    @objc func nextWaitingAgent(_ sender: Any?) { workspace.focusNextWaitingAgent() }
    @objc func showPalette(_ sender: Any?) { palette.toggle() }
    @objc func searchChats(_ sender: Any?) { palette.toggle(.chats) }
    @objc func makeTextBigger(_ sender: Any?) { workspace.textSize?.makeBigger() }
    @objc func makeTextSmaller(_ sender: Any?) { workspace.textSize?.makeSmaller() }
    @objc func makeTextNormal(_ sender: Any?) { workspace.textSize?.makeNormal() }
    @objc func showInbox(_ sender: Any?) { inbox.toggle() }
    @objc func addToQueue(_ sender: Any?) { workspace.openQueueComposer() }
    @objc func newAgentTask(_ sender: Any?) { workspace.presentNewTask() }
    @objc func showAgents(_ sender: Any?) { workspace.toggleDashboard() }
    @objc func nextStep(_ sender: Any?) { workspace.takeNextStep() }
    @objc func stopAllAgents(_ sender: Any?) { workspace.stopAllAgents() }
    @objc func continueAll(_ sender: Any?) { workspace.setContinue(true, in: workspace.model.tabs) }
    @objc func handOffAgent(_ sender: Any?) { workspace.presentHandoff() }
    @objc func toggleGitPanel(_ sender: Any?) { workspace.toggleGitPanel() }
    @objc func toggleWorktrees(_ sender: Any?) { workspace.toggleGitPanel(page: .worktrees) }
    @objc func fillGitPanel(_ sender: Any?) { workspace.toggleGitFill() }
    @objc func toggleGitBar(_ sender: Any?) { workspace.toggleGitBar() }
    @objc func showNotificationSettings(_ sender: Any?) { Task { await AlertPermission.presentFromMenu() } }
    @objc func checkForUpdates(_ sender: Any?) { updatePopover.checkNow() }
    @objc func connectClaude(_ sender: Any?) { claudeConnection.presentConnect() }
    @objc func disconnectClaude(_ sender: Any?) { claudeConnection.presentDisconnect() }
}

@MainActor
enum AppMenu {
    static let connectTitle = "Connect Claude Code…"

    static func install(menuTarget: AppMenuTarget) {
        let mainMenu = NSMenu()
        let appName = "Agent Terminal"

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        // macOS shows its own name here. The palette shows this one.
        let appMenu = NSMenu(title: appName)
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(targetItem(menuTarget, title: "Check for Updates…", action: #selector(AppMenuTarget.checkForUpdates(_:)), key: "", modifiers: []))
        appMenu.addItem(targetItem(menuTarget, title: "Settings…", action: #selector(AppMenuTarget.showSettings(_:)), key: ","))
        appMenu.addItem(targetItem(menuTarget, title: connectTitle, action: #selector(AppMenuTarget.connectClaude(_:)), key: "", modifiers: []))
        appMenu.addItem(targetItem(menuTarget, title: "Disconnect Claude Code…", action: #selector(AppMenuTarget.disconnectClaude(_:)), key: "", modifiers: []))
        appMenu.addItem(targetItem(menuTarget, title: "Notifications…", action: #selector(AppMenuTarget.showNotificationSettings(_:)), key: "", modifiers: []))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        mainMenu.addItem(makeShellMenu(menuTarget: menuTarget))
        mainMenu.addItem(makeEditMenu(menuTarget: menuTarget))
        mainMenu.addItem(makeViewMenu(menuTarget: menuTarget))
        mainMenu.addItem(makeWindowMenu())
        mainMenu.addItem(makeHelpMenu(menuTarget: menuTarget))

        NSApp.mainMenu = mainMenu
    }

    private static func makeShellMenu(menuTarget: AppMenuTarget) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Shell")
        item.submenu = menu
        menu.addItem(targetItem(menuTarget, title: "New Tab", action: #selector(AppMenuTarget.newTab(_:)), key: "t"))
        menu.addItem(targetItem(menuTarget, title: "Open Claude", action: #selector(AppMenuTarget.openClaude(_:)), key: "C", modifiers: [.command, .shift]))
        menu.addItem(submenuItem("Open Claude Account", menu: menuTarget.accountMenu))
        menu.addItem(targetItem(menuTarget, title: "Resume Claude", action: #selector(AppMenuTarget.resumeClaude(_:)), key: "c", modifiers: [.command, .option]))
        menu.addItem(targetItem(menuTarget, title: "New Agent Task", action: #selector(AppMenuTarget.newAgentTask(_:)), key: "N", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Close Tab", action: #selector(AppMenuTarget.closeTab(_:)), key: "w"))
        menu.addItem(targetItem(menuTarget, title: "Reopen Closed Tab", action: #selector(AppMenuTarget.reopenClosedTab(_:)), key: "T", modifiers: [.command, .shift]))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(targetItem(menuTarget, title: "Split Right", action: #selector(AppMenuTarget.splitRight(_:)), key: "d"))
        menu.addItem(targetItem(menuTarget, title: "Split Down", action: #selector(AppMenuTarget.splitDown(_:)), key: "D", modifiers: [.command, .shift]))
        menu.addItem(submenuItem("Layouts", menu: menuTarget.layoutMenu))
        menu.addItem(submenuItem("Saved Prompts", menu: menuTarget.promptMenu))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(arrowItem(menuTarget, title: "Focus Pane Left", action: #selector(AppMenuTarget.focusLeft(_:)), arrow: .left))
        menu.addItem(arrowItem(menuTarget, title: "Focus Pane Right", action: #selector(AppMenuTarget.focusRight(_:)), arrow: .right))
        menu.addItem(arrowItem(menuTarget, title: "Focus Pane Up", action: #selector(AppMenuTarget.focusUp(_:)), arrow: .up))
        menu.addItem(arrowItem(menuTarget, title: "Focus Pane Down", action: #selector(AppMenuTarget.focusDown(_:)), arrow: .down))
        return item
    }

    private static func makeEditMenu(menuTarget: AppMenuTarget) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Edit")
        item.submenu = menu
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(targetItem(menuTarget, title: "Copy Claude's Last Answer", action: #selector(AppMenuTarget.copyLastAnswer(_:)), key: "L", modifiers: [.command, .shift]))
        menu.addItem(withTitle: "Select All", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(NSMenuItem.separator())
        let findAction = Selector("performFindPanelAction:")
        let findItem = menu.addItem(withTitle: "Find…", action: findAction, keyEquivalent: "f")
        findItem.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        findItem.target = nil
        let findNext = menu.addItem(withTitle: "Find Next", action: findAction, keyEquivalent: "g")
        findNext.tag = Int(NSFindPanelAction.next.rawValue)
        findNext.target = nil
        let findPrev = menu.addItem(withTitle: "Find Previous", action: findAction, keyEquivalent: "G")
        findPrev.tag = Int(NSFindPanelAction.previous.rawValue)
        findPrev.target = nil
        return item
    }

    private static func makeViewMenu(menuTarget: AppMenuTarget) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "View")
        item.submenu = menu
        menu.addItem(targetItem(menuTarget, title: "Command Palette…", action: #selector(AppMenuTarget.showPalette(_:)), key: "P", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Search Chats…", action: #selector(AppMenuTarget.searchChats(_:)), key: "F", modifiers: [.command, .shift]))
        menu.addItem(NSMenuItem.separator())
        addTextSizeItems(to: menu, menuTarget: menuTarget)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(targetItem(menuTarget, title: "Agents", action: #selector(AppMenuTarget.showAgents(_:)), key: "0"))
        menu.addItem(targetItem(menuTarget, title: "Next Step of Agent's Branch", action: #selector(AppMenuTarget.nextStep(_:)), key: "M", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Stop All Agents…", action: #selector(AppMenuTarget.stopAllAgents(_:)), key: "", modifiers: []))
        menu.addItem(targetItem(menuTarget, title: "Continue All When the Limit Resets", action: #selector(AppMenuTarget.continueAll(_:)), key: "", modifiers: []))
        menu.addItem(targetItem(menuTarget, title: "Hand Off…", action: #selector(AppMenuTarget.handOffAgent(_:)), key: "", modifiers: []))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(targetItem(menuTarget, title: "Next Waiting Agent", action: #selector(AppMenuTarget.nextWaitingAgent(_:)), key: "A", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Inbox", action: #selector(AppMenuTarget.showInbox(_:)), key: "I", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Add to Prompt Queue", action: #selector(AppMenuTarget.addToQueue(_:)), key: "\r", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Send to Several Agents…", action: #selector(AppMenuTarget.sendToSeveral(_:)), key: "E", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Changes", action: #selector(AppMenuTarget.toggleGitPanel(_:)), key: "R", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Worktrees", action: #selector(AppMenuTarget.toggleWorktrees(_:)), key: "r", modifiers: [.command, .option]))
        menu.addItem(targetItem(menuTarget, title: "Browser", action: #selector(AppMenuTarget.toggleBrowser(_:)), key: "B", modifiers: [.command, .shift]))
        menu.addItem(targetItem(menuTarget, title: "Widen Changes and Worktrees", action: #selector(AppMenuTarget.fillGitPanel(_:)), key: "\r", modifiers: [.command, .option]))
        menu.addItem(targetItem(menuTarget, title: "Show Git Bar", action: #selector(AppMenuTarget.toggleGitBar(_:)), key: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(targetItem(menuTarget, title: "Move Tab Left", action: #selector(AppMenuTarget.moveTabLeft(_:)), key: ""))
        menu.addItem(targetItem(menuTarget, title: "Move Tab Right", action: #selector(AppMenuTarget.moveTabRight(_:)), key: ""))
        menu.addItem(NSMenuItem.separator())
        for index in 1 ... 9 {
            let tabItem = targetItem(menuTarget, title: "Tab \(index)", action: #selector(AppMenuTarget.selectTab(_:)), key: "\(index)", modifiers: [.command])
            tabItem.tag = index
            menu.addItem(tabItem)
        }
        return item
    }

    private static func addTextSizeItems(to menu: NSMenu, menuTarget: AppMenuTarget) {
        let bigger = #selector(AppMenuTarget.makeTextBigger(_:))
        menu.addItem(targetItem(menuTarget, title: "Bigger Text", action: bigger, key: "+"))
        // The same key as "+" without Shift.
        let withoutShift = targetItem(menuTarget, title: "Bigger Text", action: bigger, key: "=")
        withoutShift.isHidden = true
        withoutShift.allowsKeyEquivalentWhenHidden = true
        menu.addItem(withoutShift)
        menu.addItem(targetItem(menuTarget, title: "Smaller Text", action: #selector(AppMenuTarget.makeTextSmaller(_:)), key: "-"))
        menu.addItem(targetItem(menuTarget, title: "Normal Text Size", action: #selector(AppMenuTarget.makeTextNormal(_:)), key: "0", modifiers: [.command, .option]))
    }

    private static func makeWindowMenu() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Window")
        item.submenu = menu
        menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        return item
    }

    private static func makeHelpMenu(menuTarget: AppMenuTarget) -> NSMenuItem {
        let menu = NSMenu(title: "Help")
        menu.addItem(targetItem(menuTarget, title: "Keyboard Shortcuts", action: #selector(AppMenuTarget.showShortcuts(_:)), key: "/"))
        NSApp.helpMenu = menu
        return submenuItem("Help", menu: menu)
    }

    static func submenuItem(_ title: String, menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func targetItem(
        _ target: NSObject,
        title: String,
        action: Selector,
        key: String,
        modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        item.keyEquivalentModifierMask = modifiers
        return item
    }

    private enum ArrowKey {
        case left, right, up, down
        var string: String {
            switch self {
            case .left: return "\u{F702}"
            case .right: return "\u{F703}"
            case .up: return "\u{F700}"
            case .down: return "\u{F701}"
            }
        }
    }

    private static func arrowItem(_ target: NSObject, title: String, action: Selector, arrow: ArrowKey) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: arrow.string)
        item.target = target
        item.keyEquivalentModifierMask = [.command, .option]
        return item
    }
}