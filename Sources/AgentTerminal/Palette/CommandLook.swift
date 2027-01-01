import AppKit

/// Where a command belongs, in the order of the palette and of the shortcuts page.
enum CommandGroup: String, CaseIterable {
    case search = "Search"
    case agents = "Claude and agents"
    case tabs = "Tabs and splits"
    case panels = "Changes and browser"
    case text = "Text"
    /// Only on the shortcuts page: these keys work in one place and are not in a menu.
    case request = "Answering a request, in the inbox and on the Agents page"
    case review = "Reading changes"
    case app = "App"
}

/// The icon of a command, its group, and a few words for a command whose name does not say enough.
struct CommandLook {
    let symbol: String
    /// Nil for a tab or a chat.
    let group: CommandGroup?
    var detail: String?

    init(_ symbol: String, _ group: CommandGroup?, _ detail: String? = nil) {
        self.symbol = symbol
        self.group = group
        self.detail = detail
    }

    /// A command that is not in the list still looks right under the menu it is in.
    static func of(_ action: Selector, menu: String?) -> CommandLook {
        known[action] ?? CommandLook("command", menuGroups[menu ?? ""] ?? .app)
    }

    private static let menuGroups: [String: CommandGroup] = ["Shell": .tabs, "Edit": .text, "View": .panels]

    static let known: [Selector: CommandLook] = [
        #selector(AppMenuTarget.showPalette(_:)): .init("magnifyingglass", .search),
        #selector(AppMenuTarget.searchChats(_:)): .init("bubble.left.and.text.bubble.right", .search, "Find an old chat by its words"),
        Selector(("performFindPanelAction:")): .init("text.magnifyingglass", .search, "In the terminal"),

        #selector(AppMenuTarget.openClaude(_:)): .init("sparkle", .agents, "In a new tab"),
        #selector(AppMenuTarget.openClaudeAccount(_:)): .init("person.crop.circle", .agents, "Open with this account"),
        #selector(AppMenuTarget.resumeClaude(_:)): .init("arrow.clockwise", .agents, "Go on with the chat of this tab"),
        #selector(AppMenuTarget.newAgentTask(_:)): .init("plus.square.on.square", .agents, "Give an agent its own copy of the project"),
        #selector(AppMenuTarget.showAgents(_:)): .init("person.2", .agents, "All agents on one page"),
        #selector(AppMenuTarget.nextWaitingAgent(_:)): .init("bell", .agents, "Go to the agent that needs you"),
        #selector(AppMenuTarget.showInbox(_:)): .init("tray", .agents, "Answer what agents ask"),
        #selector(AppMenuTarget.showHistory(_:)): .init("clock", .agents, "Every notification of the app"),
        #selector(AppMenuTarget.addToQueue(_:)): .init("text.badge.plus", .agents, "Sent when the agent is done"),
        #selector(AppMenuTarget.sendToSeveral(_:)): .init("paperplane", .agents, "One prompt for the agents you choose"),
        #selector(AppMenuTarget.sendSavedPrompt(_:)): .init("text.quote", .agents, "Send this saved prompt"),
        #selector(AppMenuTarget.savePrompt(_:)): .init("square.and.pencil", .agents, "Keep a prompt you use often"),
        #selector(AppMenuTarget.deletePrompt(_:)): .init("trash", .agents),
        #selector(AppMenuTarget.copyLastAnswer(_:)): .init("doc.on.doc", .agents, "The whole answer as plain text"),
        #selector(AppMenuTarget.nextStep(_:)): .init("arrow.triangle.branch", .agents, "Commit, pull request or merge"),
        #selector(AppMenuTarget.handOffAgent(_:)): .init("arrowshape.turn.up.right", .agents, "Give the work to a new agent"),
        #selector(AppMenuTarget.continueAll(_:)): .init("clock.arrow.circlepath", .agents),
        #selector(AppMenuTarget.stopAllAgents(_:)): .init("stop.circle", .agents),

        #selector(AppMenuTarget.newTab(_:)): .init("plus", .tabs),
        #selector(AppMenuTarget.closeTab(_:)): .init("xmark", .tabs),
        #selector(AppMenuTarget.reopenClosedTab(_:)): .init("arrow.uturn.backward", .tabs, "With its folder and its chat"),
        #selector(AppMenuTarget.splitRight(_:)): .init("rectangle.split.2x1", .tabs),
        #selector(AppMenuTarget.splitDown(_:)): .init("rectangle.split.1x2", .tabs),
        #selector(AppMenuTarget.openLayout(_:)): .init("rectangle.3.group", .tabs, "Open this layout"),
        #selector(AppMenuTarget.openPreset(_:)): .init("rectangle.split.2x2", .tabs, "Empty terminals in this folder"),
        #selector(AppMenuTarget.saveLayout(_:)): .init("rectangle.badge.plus", .tabs, "Keep these splits to open them again"),
        #selector(AppMenuTarget.deleteLayout(_:)): .init("trash", .tabs),
        #selector(AppMenuTarget.focusLeft(_:)): .init("arrow.left", .tabs),
        #selector(AppMenuTarget.focusRight(_:)): .init("arrow.right", .tabs),
        #selector(AppMenuTarget.focusUp(_:)): .init("arrow.up", .tabs),
        #selector(AppMenuTarget.focusDown(_:)): .init("arrow.down", .tabs),
        #selector(AppMenuTarget.moveTabLeft(_:)): .init("arrow.left.to.line", .tabs),
        #selector(AppMenuTarget.moveTabRight(_:)): .init("arrow.right.to.line", .tabs),
        #selector(AppMenuTarget.selectTab(_:)): .init("number", .tabs),

        #selector(AppMenuTarget.toggleGitPanel(_:)): .init("plus.forwardslash.minus", .panels, "What changed in this folder"),
        #selector(AppMenuTarget.toggleWorktrees(_:)): .init("square.stack.3d.up", .panels, "All copies of this project"),
        #selector(AppMenuTarget.toggleBrowser(_:)): .init("globe", .panels),
        #selector(AppMenuTarget.fillGitPanel(_:)): .init("arrow.left.and.right", .panels),
        #selector(AppMenuTarget.toggleGitBar(_:)): .init("dock.rectangle", .panels),

        #selector(AppMenuTarget.toggleSidebar(_:)): .init("sidebar.left", .panels, "Projects and their tabs"),
        #selector(AppMenuTarget.toggleFocusMode(_:)): .init("rectangle.inset.filled", .panels, "Only one terminal of this tab"),
        #selector(AppMenuTarget.toggleZenMode(_:)): .init("moon", .panels, "One agent in full screen and nothing else"),
        #selector(AppMenuTarget.toggleCompact(_:)): .init("rectangle.compress.vertical", .panels, "Less space, more on screen"),
        #selector(AppMenuTarget.toggleMiniMap(_:)): .init("map", .panels, "The whole terminal beside its text"),

        #selector(AppMenuTarget.makePaneTextBigger(_:)): .init("textformat.size.larger", .text),
        #selector(AppMenuTarget.makePaneTextSmaller(_:)): .init("textformat.size.smaller", .text),
        #selector(AppMenuTarget.makePaneTextNormal(_:)): .init("textformat.size", .text),
        #selector(AppMenuTarget.makeTextBigger(_:)): .init("textformat.size.larger", .text),
        #selector(AppMenuTarget.makeTextSmaller(_:)): .init("textformat.size.smaller", .text),
        #selector(AppMenuTarget.makeTextNormal(_:)): .init("textformat.size", .text),
        Selector(("undo:")): .init("arrow.uturn.backward", .text),
        Selector(("redo:")): .init("arrow.uturn.forward", .text),
        #selector(NSText.cut(_:)): .init("scissors", .text),
        #selector(NSText.copy(_:)): .init("doc.on.doc", .text),
        #selector(NSText.paste(_:)): .init("doc.on.clipboard", .text),
        #selector(NSResponder.selectAll(_:)): .init("selection.pin.in.out", .text),

        #selector(AppMenuTarget.showSettings(_:)): .init("gearshape", .app),
        #selector(AppMenuTarget.showShortcuts(_:)): .init("keyboard", .app, "Every shortcut on one page"),
        #selector(AppMenuTarget.connectClaude(_:)): .init("link", .app, "So the app knows what Claude does"),
        #selector(AppMenuTarget.disconnectClaude(_:)): .init("minus.circle", .app),
        #selector(AppMenuTarget.showNotificationSettings(_:)): .init("bell.badge", .app),
        #selector(AppMenuTarget.checkForUpdates(_:)): .init("arrow.down.circle", .app),
        #selector(NSWindow.performMiniaturize(_:)): .init("minus", .app),
        #selector(NSWindow.performZoom(_:)): .init("arrow.up.left.and.arrow.down.right", .app),
        #selector(NSApplication.orderFrontStandardAboutPanel(_:)): .init("info.circle", .app),
        #selector(NSApplication.terminate(_:)): .init("power", .app),
    ]
}
