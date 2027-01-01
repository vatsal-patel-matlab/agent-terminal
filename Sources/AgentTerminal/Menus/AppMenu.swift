import AgentCore
import AppKit

@MainActor
final class AppMenuTarget: NSObject, NSMenuItemValidation, NSMenuDelegate {
    private let workspace: WorkspaceController
    private let claudeConnection: ClaudeConnection
    private let inbox: InboxPanel
    private let updatePopover: UpdatePopover
    private let palette: CommandPalette
    private let history: AlertHistoryWindow
    let accountMenu = NSMenu()
    let layoutMenu = NSMenu()
    let promptMenu = NSMenu()

    init(
        workspace: WorkspaceController, claudeConnection: ClaudeConnection, inbox: InboxPanel,
        updatePopover: UpdatePopover, palette: CommandPalette, history: AlertHistoryWindow
    ) {
        self.workspace = workspace
        self.claudeConnection = claudeConnection
        self.inbox = inbox
        self.updatePopover = updatePopover
        self.palette = palette
        self.history = history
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
        if let isOn = isOn(menuItem.action) { menuItem.state = isOn ? .on : .off }
        if menuItem.action == #selector(resumeClaude(_:)) { return workspace.mayResumeFocusedPane }
        if menuItem.action == #selector(reopenClosedTab(_:)) { return workspace.mayReopenClosedTab }
        if menuItem.action == #selector(saveLayout(_:)) { return workspace.maySaveLayout }
        if menuItem.action == #selector(sendSavedPrompt(_:)) { return workspace.chosenAgent != nil }
        if menuItem.action == #selector(copyLastAnswer(_:)) { return workspace.lastAnswer != nil }
        if menuItem.action == #selector(continueAll(_:)) { return workspace.mayContinueAll }
        if menuItem.action == #selector(sendToSeveral(_:)) { return workspace.hasAgents }
        return true
    }

    /// Nil for what cannot be on.
    private func isOn(_ action: Selector?) -> Bool? {
        let settings = workspace.settings.settings
        switch action {
        case #selector(toggleGitBar(_:)): return workspace.showGitBar
        case #selector(toggleSidebar(_:)): return settings.showsSidebar
        case #selector(toggleCompact(_:)): return settings.compact
        case #selector(toggleMiniMap(_:)): return settings.showsMiniMap
        case #selector(toggleFocusMode(_:)): return workspace.isFocusMode
        case #selector(toggleZenMode(_:)): return workspace.isZenMode
        default: return nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        switch menu {
        case layoutMenu:
            menu.items = savedItems(
                of: workspace.layouts, noun: "Layout", open: #selector(openLayout(_:)),
                save: #selector(saveLayout(_:)), delete: #selector(deleteLayout(_:))
            ) + [.separator()] + LayoutPreset.allCases.map { preset in
                let item = savedItem(preset.name, name: nil, action: #selector(openPreset(_:)))
                item.representedObject = preset.rawValue
                return item
            }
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
    @objc func openPreset(_ sender: NSMenuItem) {
        savedName(of: sender).flatMap(LayoutPreset.init(rawValue:)).map(workspace.openPreset)
    }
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
    /// In a window of its own, such as Settings, the keys close that window and not a tab behind it.
    @objc func closeTab(_ sender: Any?) {
        // A sheet waits for an answer about the tab behind it.
        if NSApp.keyWindow?.sheetParent != nil { return NSSound.beep() }
        if let key = NSApp.keyWindow, key !== workspace.window, key.styleMask.contains(.closable) {
            key.performClose(nil)
        } else {
            workspace.closeFocusedTab()
        }
    }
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
    @objc func makePaneTextBigger(_ sender: Any?) { workspace.changeTextSize(by: 1) }
    @objc func makePaneTextSmaller(_ sender: Any?) { workspace.changeTextSize(by: -1) }
    @objc func makePaneTextNormal(_ sender: Any?) { workspace.resetTextSize() }
    @objc func showHistory(_ sender: Any?) { history.toggle() }
    @objc func toggleSidebar(_ sender: Any?) { workspace.toggleSidebar() }
    @objc func toggleFocusMode(_ sender: Any?) { workspace.toggleFocusMode() }
    @objc func toggleZenMode(_ sender: Any?) { workspace.toggleZenMode() }
    @objc func toggleCompact(_ sender: Any?) { workspace.toggleCompact() }
    @objc func toggleMiniMap(_ sender: Any?) { workspace.toggleMiniMap() }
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

    static func install(menuTarget: AppMenuTarget, shortcuts: ShortcutRules) {
        let mainMenu = NSMenu()
        let appName = "Agent Terminal"

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        // macOS shows its own name here. The palette shows this one.
        let appMenu = NSMenu(title: appName)
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(targetItem(menuTarget, title: "Check for Updates…", action: #selector(AppMenuTarget.checkForUpdates(_:)), key: "", modifiers: []))
        appMenu.addItem(actionItem(.settings, #selector(AppMenuTarget.showSettings(_:)), menuTarget, shortcuts))
        appMenu.addItem(targetItem(menuTarget, title: connectTitle, action: #selector(AppMenuTarget.connectClaude(_:)), key: "", modifiers: []))
        appMenu.addItem(targetItem(menuTarget, title: "Disconnect Claude Code…", action: #selector(AppMenuTarget.disconnectClaude(_:)), key: "", modifiers: []))
        appMenu.addItem(targetItem(menuTarget, title: "Notifications…", action: #selector(AppMenuTarget.showNotificationSettings(_:)), key: "", modifiers: []))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        mainMenu.addItem(makeShellMenu(menuTarget: menuTarget, shortcuts: shortcuts))
        mainMenu.addItem(makeEditMenu(menuTarget: menuTarget, shortcuts: shortcuts))
        mainMenu.addItem(makeViewMenu(menuTarget: menuTarget, shortcuts: shortcuts))
        mainMenu.addItem(makeWindowMenu())
        mainMenu.addItem(makeHelpMenu(menuTarget: menuTarget, shortcuts: shortcuts))

        NSApp.mainMenu = mainMenu
    }

    private static func makeShellMenu(menuTarget: AppMenuTarget, shortcuts: ShortcutRules) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Shell")
        item.submenu = menu
        menu.addItem(actionItem(.newTab, #selector(AppMenuTarget.newTab(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.openClaude, #selector(AppMenuTarget.openClaude(_:)), menuTarget, shortcuts))
        menu.addItem(submenuItem("Open Claude Account", menu: menuTarget.accountMenu))
        menu.addItem(actionItem(.resumeClaude, #selector(AppMenuTarget.resumeClaude(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.newTask, #selector(AppMenuTarget.newAgentTask(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.closeTab, #selector(AppMenuTarget.closeTab(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.reopenTab, #selector(AppMenuTarget.reopenClosedTab(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.splitRight, #selector(AppMenuTarget.splitRight(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.splitDown, #selector(AppMenuTarget.splitDown(_:)), menuTarget, shortcuts))
        menu.addItem(submenuItem("Layouts", menu: menuTarget.layoutMenu))
        menu.addItem(submenuItem("Saved Prompts", menu: menuTarget.promptMenu))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.focusLeft, #selector(AppMenuTarget.focusLeft(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.focusRight, #selector(AppMenuTarget.focusRight(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.focusUp, #selector(AppMenuTarget.focusUp(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.focusDown, #selector(AppMenuTarget.focusDown(_:)), menuTarget, shortcuts))
        return item
    }

    private static func makeEditMenu(menuTarget: AppMenuTarget, shortcuts: ShortcutRules) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Edit")
        item.submenu = menu
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(actionItem(.copyAnswer, #selector(AppMenuTarget.copyLastAnswer(_:)), menuTarget, shortcuts))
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

    private static func makeViewMenu(menuTarget: AppMenuTarget, shortcuts: ShortcutRules) -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "View")
        item.submenu = menu
        menu.addItem(actionItem(.palette, #selector(AppMenuTarget.showPalette(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.searchChats, #selector(AppMenuTarget.searchChats(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        addTextSizeItems(to: menu, menuTarget: menuTarget, shortcuts: shortcuts)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.agents, #selector(AppMenuTarget.showAgents(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.nextStep, #selector(AppMenuTarget.nextStep(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.stopAll, #selector(AppMenuTarget.stopAllAgents(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.continueAll, #selector(AppMenuTarget.continueAll(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.handOff, #selector(AppMenuTarget.handOffAgent(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.nextWaiting, #selector(AppMenuTarget.nextWaitingAgent(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.inbox, #selector(AppMenuTarget.showInbox(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.history, #selector(AppMenuTarget.showHistory(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.addToQueue, #selector(AppMenuTarget.addToQueue(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.sendToSeveral, #selector(AppMenuTarget.sendToSeveral(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.changes, #selector(AppMenuTarget.toggleGitPanel(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.worktrees, #selector(AppMenuTarget.toggleWorktrees(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.browser, #selector(AppMenuTarget.toggleBrowser(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.fillChanges, #selector(AppMenuTarget.fillGitPanel(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.gitBar, #selector(AppMenuTarget.toggleGitBar(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.sidebar, #selector(AppMenuTarget.toggleSidebar(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.focusMode, #selector(AppMenuTarget.toggleFocusMode(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.zenMode, #selector(AppMenuTarget.toggleZenMode(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.compact, #selector(AppMenuTarget.toggleCompact(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.miniMap, #selector(AppMenuTarget.toggleMiniMap(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(actionItem(.moveTabLeft, #selector(AppMenuTarget.moveTabLeft(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.moveTabRight, #selector(AppMenuTarget.moveTabRight(_:)), menuTarget, shortcuts))
        menu.addItem(NSMenuItem.separator())
        for index in 1 ... 9 {
            let tabItem = targetItem(menuTarget, title: "Tab \(index)", action: #selector(AppMenuTarget.selectTab(_:)), key: "\(index)", modifiers: [.command])
            tabItem.tag = index
            menu.addItem(tabItem)
        }
        return item
    }

    private static func addTextSizeItems(to menu: NSMenu, menuTarget: AppMenuTarget, shortcuts: ShortcutRules) {
        let bigger = #selector(AppMenuTarget.makeTextBigger(_:))
        menu.addItem(actionItem(.biggerText, bigger, menuTarget, shortcuts))
        if !shortcuts.isChanged(.biggerText) {
            // The same key as "+" without Shift.
            let withoutShift = targetItem(menuTarget, title: AppAction.biggerText.title, action: bigger, key: "=")
            withoutShift.isHidden = true
            withoutShift.allowsKeyEquivalentWhenHidden = true
            menu.addItem(withoutShift)
        }
        menu.addItem(actionItem(.smallerText, #selector(AppMenuTarget.makeTextSmaller(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.resetText, #selector(AppMenuTarget.makeTextNormal(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.biggerPaneText, #selector(AppMenuTarget.makePaneTextBigger(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.smallerPaneText, #selector(AppMenuTarget.makePaneTextSmaller(_:)), menuTarget, shortcuts))
        menu.addItem(actionItem(.resetPaneText, #selector(AppMenuTarget.makePaneTextNormal(_:)), menuTarget, shortcuts))
    }

    private static func makeWindowMenu() -> NSMenuItem {
        let item = NSMenuItem()
        let menu = NSMenu(title: "Window")
        item.submenu = menu
        menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        return item
    }

    private static func makeHelpMenu(menuTarget: AppMenuTarget, shortcuts: ShortcutRules) -> NSMenuItem {
        let menu = NSMenu(title: "Help")
        menu.addItem(actionItem(.shortcuts, #selector(AppMenuTarget.showShortcuts(_:)), menuTarget, shortcuts))
        NSApp.helpMenu = menu
        return submenuItem("Help", menu: menu)
    }

    static func submenuItem(_ title: String, menu: NSMenu) -> NSMenuItem {
        // After a change of the shortcuts, the saved ones are still in the earlier menu. AppKit stops the app for that.
        menu.supermenu?.items.first { $0.submenu === menu }?.submenu = nil
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func actionItem(
        _ action: AppAction, _ selector: Selector, _ target: AppMenuTarget, _ shortcuts: ShortcutRules
    ) -> NSMenuItem {
        let keys = shortcuts.shortcut(for: action)?.menuKey
        let item = targetItem(target, title: action.title, action: selector, key: keys?.key ?? "", modifiers: keys?.modifiers ?? [])
        item.representedObject = action
        // The user pressed these on this keyboard, so macOS must not move them to other keys.
        if shortcuts.isChanged(action) { item.allowsAutomaticKeyEquivalentLocalization = false }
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
}
