import AgentCore
import AppKit
import SwiftUI

enum DashboardLook {
    static let railWidth: CGFloat = 308
    static let narrowRailWidth: CGFloat = 264
    static let narrowWidth: CGFloat = 960
    /// Longer lines are hard to read.
    static let readingWidth: CGFloat = 720
    static let deskPadding: CGFloat = 16
    static let terminalPadding: CGFloat = 12
}

extension Color {
    init(_ color: NSColor) { self.init(nsColor: color) }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color(Theme.hairline)).frame(height: 1)
    }
}

enum DashboardButtonKind {
    case accent
    case filled
    case quiet
}

struct DashboardButtonStyle: ButtonStyle {
    let kind: DashboardButtonKind
    var fillsWidth = false
    var isSmall = false

    func makeBody(configuration: Configuration) -> some View {
        Face(kind: kind, fillsWidth: fillsWidth, isSmall: isSmall, configuration: configuration)
    }

    private struct Face: View {
        let kind: DashboardButtonKind
        let fillsWidth: Bool
        let isSmall: Bool
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: isSmall ? 12 : 13, weight: kind == .accent ? .medium : .regular))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .fixedSize(horizontal: !fillsWidth, vertical: false)
                .padding(.horizontal, isSmall ? 8 : 12)
                .frame(height: isSmall ? 24 : 28)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
        }

        private var isLit: Bool { isEnabled && (hovering || configuration.isPressed) }

        private var foreground: Color {
            switch kind {
            case .accent: return Color(Theme.onAccent)
            case .filled: return Color(Theme.text)
            case .quiet: return Color(isLit ? Theme.text : Theme.mutedText)
            }
        }

        private var background: Color {
            switch kind {
            case .accent: return Color(isLit ? Theme.accentHover : Theme.accent)
            case .filled: return Color(Theme.ink).opacity(configuration.isPressed ? 0.17 : isLit ? 0.13 : 0.08)
            case .quiet: return isLit ? Color(Theme.hover) : .clear
            }
        }
    }
}

extension DashboardAction {
    var title: String {
        switch self {
        case .openTab: return "Terminal"
        case .tryIt: return "Try it"
        case .handOff: return "Hand off…"
        case .moveToCopy: return "Move to separate copy…"
        case .stop: return "Stop agent, keep its work…"
        case .startNow: return "Start now"
        case .edit: return "Edit"
        case .remove: return "Remove from list…"
        case .removeWorktree: return BranchAction.remove.title
        case .reopen: return BranchAction.startClaude.title
        }
    }

    func hint(_ shortcuts: ShortcutRules) -> String {
        switch self {
        case .openTab:
            let back = shortcuts.shortcut(for: .agents).map { " \($0.symbols) brings you back." } ?? ""
            return "Leaves this page and shows this terminal in its tab (⌘O).\(back)"
        case .tryIt: return "Runs the agent's work in a new tab, so you can check it yourself"
        case .moveToCopy: return "Gives this agent its own folder and branch, so agents cannot change each other's files"
        case .handOff: return "Gives this work to another agent"
        case .stop: return "Ends the agent and closes its tab. Its worktree stays in the list."
        case .startNow: return "Starts this task without waiting"
        case .edit: return "Changes this task"
        case .remove: return "Removes this task from the list"
        case .removeWorktree: return "Deletes the folder. Asks first."
        case .reopen: return "Starts Claude in this folder. You stay on this page."
        }
    }

    var symbol: String {
        switch self {
        case .openTab: return "arrow.up.right"
        case .tryIt, .startNow: return "play"
        case .handOff: return "arrowshape.turn.up.right"
        case .moveToCopy: return "square.on.square"
        case .stop: return "stop.circle"
        case .edit: return "pencil"
        case .remove, .removeWorktree: return "trash"
        case .reopen: return "sparkle"
        }
    }
}
