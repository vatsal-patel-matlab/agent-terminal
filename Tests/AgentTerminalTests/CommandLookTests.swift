import AgentCore
import AppKit
import Testing
@testable import AgentTerminal

/// The real menus, without a window and without the user's settings.
@MainActor
struct PracticeMenus {
    let home: PracticeHome
    let workspace: WorkspaceController
    let target: AppMenuTarget

    init() throws {
        home = try PracticeHome()
        let store = AgentStore()
        workspace = WorkspaceController(store: store, socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings)
        let updates = UpdateController(
            current: nil, mayReplace: false,
            actions: .init(fetch: { Data() }, download: { _ in .success("") }, quit: {}, replace: { _, _ in }),
            defaults: home.defaults
        )
        let requests = RequestController(store: store, isOnScreen: { _ in false })
        target = AppMenuTarget(
            workspace: workspace, claudeConnection: ClaudeConnection(accounts: home.accounts),
            inbox: InboxPanel(requests: requests, store: store, placeOf: { _ in "" }, folderOf: { _ in "" }, onOpen: { _ in }),
            updatePopover: UpdatePopover(updates: updates, button: UpdateButton(), workingAgents: { 0 }),
            palette: CommandPalette(workspace: workspace, defaults: home.defaults),
            history: AlertHistoryWindow(store: AlertHistoryStore(), isOpen: { _ in false }, onOpen: { _ in })
        )
        _ = NSApplication.shared
        AppMenu.install(menuTarget: target, shortcuts: workspace.settings.shortcuts)
    }

    static func items(in menu: NSMenu?) -> [NSMenuItem] {
        (menu?.items ?? []).flatMap { $0.submenu.map { items(in: $0) } ?? [$0] }.filter { !$0.isSeparatorItem }
    }
}

@MainActor
struct CommandLookTests {
    @Test func everyMenuCommandHasItsOwnIcon() throws {
        let menus = try PracticeMenus()
        let commands = PracticeMenus.items(in: NSApp.mainMenu).filter { $0.target === menus.target }
        #expect(commands.count > 30)
        for item in commands {
            let action = try #require(item.action)
            #expect(CommandLook.known[action] != nil, "\(item.title)")
        }
    }

    @Test func everyIconExists() {
        let looks = Array(CommandLook.known.values) + ShortcutItem.others.map(\.look)
        let symbols = looks.map(\.symbol) + SettingsPage.allCases.map(\.symbol)
        for symbol in Set(symbols) {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test func noShortcutIsUsedTwiceAndAllAreOnThePage() throws {
        _ = try PracticeMenus()
        let shown = MenuCommands.shortcuts(in: NSApp.mainMenu)
        let keys = shown.map(\.keys).filter { !$0.isEmpty }
        #expect(Set(keys).count == keys.count)
        #expect(keys.contains("⇧⌘P") && keys.contains("⌘/") && keys.contains("⌥⌘←"))
        // Not usable right now, but still a shortcut to learn.
        #expect(keys.contains("⇧⌘T"))
    }

    @Test func everyActionIsInTheMenusAndChangedKeysReachThem() throws {
        let menus = try PracticeMenus()
        let actions = MenuCommands.shortcuts(in: NSApp.mainMenu).compactMap(\.action)
        #expect(Set(actions) == Set(AppAction.allCases))
        #expect(actions.count == AppAction.allCases.count)
        AppMenu.install(menuTarget: menus.target, shortcuts: ShortcutRules(changed: ["inbox": "cmd+j", "agents": ""]))
        let changed = MenuCommands.shortcuts(in: NSApp.mainMenu)
        #expect(changed.first { $0.action == .inbox }?.keys == "⌘J")
        #expect(changed.first { $0.action == .agents }?.keys == "")
    }

    @Test func aShortcutIsCutIntoKeys() {
        #expect(KeycapsView.keys(of: "⇧⌘P") == ["⇧", "⌘", "P"])
        #expect(KeycapsView.keys(of: "⌘ click") == ["⌘", "click"])
        #expect(KeycapsView.keys(of: "↩") == ["↩"])
        #expect(KeycapsView.keys(of: "") == [])
    }
}
