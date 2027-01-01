import Foundation

/// Every action whose keys the user can change. The menus take their titles and keys from here.
public enum AppAction: String, CaseIterable, Sendable {
    case settings, shortcuts, palette, searchChats
    case newTab, openClaude, resumeClaude, newTask, closeTab, reopenTab, splitRight, splitDown, focusLeft, focusRight, focusUp, focusDown
    case agents, nextStep, stopAll, continueAll, handOff
    case nextWaiting, inbox, history, addToQueue, sendToSeveral, copyAnswer
    case changes, worktrees, browser, fillChanges, gitBar
    case sidebar, focusMode, zenMode, compact, miniMap
    case biggerText, smallerText, resetText, biggerPaneText, smallerPaneText, resetPaneText
    case moveTabLeft, moveTabRight

    public var title: String {
        switch self {
        case .settings: return "Settings…"
        case .shortcuts: return "Keyboard Shortcuts"
        case .palette: return "Command Palette…"
        case .searchChats: return "Search Chats…"
        case .newTab: return "New Tab"
        case .openClaude: return "Open Claude"
        case .resumeClaude: return "Resume Claude"
        case .newTask: return "New Agent Task"
        case .closeTab: return "Close Tab"
        case .reopenTab: return "Reopen Closed Tab"
        case .splitRight: return "Split Right"
        case .splitDown: return "Split Down"
        case .focusLeft: return "Focus Pane Left"
        case .focusRight: return "Focus Pane Right"
        case .focusUp: return "Focus Pane Up"
        case .focusDown: return "Focus Pane Down"
        case .agents: return "Agents"
        case .nextStep: return "Next Step of Agent's Branch"
        case .stopAll: return "Stop All Agents…"
        case .continueAll: return "Continue All When the Limit Resets"
        case .handOff: return "Hand Off…"
        case .nextWaiting: return "Next Waiting Agent"
        case .inbox: return "Inbox"
        case .history: return "Notification History"
        case .addToQueue: return "Add to Prompt Queue"
        case .sendToSeveral: return "Send to Several Agents…"
        case .copyAnswer: return "Copy Claude's Last Answer"
        case .changes: return "Changes"
        case .worktrees: return "Worktrees"
        case .browser: return "Browser"
        case .fillChanges: return "Widen Changes and Worktrees"
        case .gitBar: return "Show Git Bar"
        case .sidebar: return "Sidebar"
        case .focusMode: return "Focus Mode"
        case .zenMode: return "Zen Mode"
        case .compact: return "Compact Mode"
        case .miniMap: return "Mini-map"
        case .biggerText: return "Bigger Text"
        case .smallerText: return "Smaller Text"
        case .resetText: return "Normal Text Size"
        case .biggerPaneText: return "Bigger Text in This Terminal"
        case .smallerPaneText: return "Smaller Text in This Terminal"
        case .resetPaneText: return "Normal Text in This Terminal"
        case .moveTabLeft: return "Move Tab Left"
        case .moveTabRight: return "Move Tab Right"
        }
    }

    public var defaultShortcut: Shortcut? { defaultKeys.flatMap(Shortcut.init(text:)) }

    private var defaultKeys: String? {
        switch self {
        case .settings: return "cmd+,"
        case .shortcuts: return "cmd+/"
        case .palette: return "shift+cmd+p"
        case .searchChats: return "shift+cmd+f"
        case .newTab: return "cmd+t"
        case .openClaude: return "shift+cmd+c"
        case .resumeClaude: return "opt+cmd+c"
        case .newTask: return "shift+cmd+n"
        case .closeTab: return "cmd+w"
        case .reopenTab: return "shift+cmd+t"
        case .splitRight: return "cmd+d"
        case .splitDown: return "shift+cmd+d"
        case .focusLeft: return "opt+cmd+left"
        case .focusRight: return "opt+cmd+right"
        case .focusUp: return "opt+cmd+up"
        case .focusDown: return "opt+cmd+down"
        case .agents: return "cmd+0"
        case .nextStep: return "shift+cmd+m"
        case .nextWaiting: return "shift+cmd+a"
        case .inbox: return "shift+cmd+i"
        case .history: return "shift+cmd+h"
        case .addToQueue: return "shift+cmd+enter"
        case .sendToSeveral: return "shift+cmd+e"
        case .copyAnswer: return "shift+cmd+l"
        case .changes: return "shift+cmd+r"
        case .worktrees: return "opt+cmd+r"
        case .browser: return "shift+cmd+b"
        case .fillChanges: return "opt+cmd+enter"
        case .sidebar: return "ctrl+cmd+s"
        case .focusMode: return "opt+cmd+f"
        case .zenMode: return "ctrl+cmd+z"
        case .compact: return "ctrl+cmd+c"
        case .miniMap: return "ctrl+cmd+m"
        case .biggerText: return "cmd++"
        case .smallerText: return "cmd+-"
        case .resetText: return "opt+cmd+0"
        case .biggerPaneText: return "ctrl+cmd+="
        case .smallerPaneText: return "ctrl+cmd+-"
        case .resetPaneText: return "ctrl+cmd+0"
        case .stopAll, .continueAll, .handOff, .gitBar, .moveTabLeft, .moveTabRight: return nil
        }
    }
}
