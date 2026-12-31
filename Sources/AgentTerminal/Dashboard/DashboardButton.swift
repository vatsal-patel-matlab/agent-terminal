import AgentCore
import AppKit
import SwiftUI

enum DashboardLook {
    static let railWidth: CGFloat = 300
    static let narrowRailWidth: CGFloat = 244
    static let narrowWidth: CGFloat = 960
    /// Longer lines are hard to read.
    static let readingWidth: CGFloat = 720
    static let deskPadding: CGFloat = 28
    static let timeWidth: CGFloat = 48
    static let sheet = Theme.rgb(0x171B24)
    static let codeText = Theme.rgb(0xAEB6C8)
    static let bright = Theme.rgb(0xF1F4FA)
    static let accentHover = Theme.rgb(0xA0AEFF)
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

    func makeBody(configuration: Configuration) -> some View {
        Face(kind: kind, configuration: configuration)
    }

    private struct Face: View {
        let kind: DashboardButtonKind
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: kind == .accent ? .semibold : .regular))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { hovering = $0 }
        }

        private var isLit: Bool { isEnabled && (hovering || configuration.isPressed) }

        private var foreground: Color {
            switch kind {
            case .accent: return Color(Theme.window)
            case .filled: return Color(Theme.text)
            case .quiet: return Color(isLit ? Theme.text : Theme.mutedText)
            }
        }

        private var background: Color {
            switch kind {
            case .accent: return Color(isLit ? DashboardLook.accentHover : Theme.accent)
            case .filled: return Color.white.opacity(configuration.isPressed ? 0.17 : isLit ? 0.13 : 0.08)
            case .quiet: return isLit ? Color(Theme.hover) : .clear
            }
        }
    }
}

extension DashboardAction {
    var title: String {
        switch self {
        case .openTab: return "Open tab"
        case .tryIt: return "Try it"
        case .review: return "Review"
        case .merge: return "Merge…"
        case .handOff: return "Hand off…"
        case .stop: return "Close, keep the branch…"
        case .startNow: return "Start now"
        case .edit: return "Edit"
        case .remove: return "Remove"
        case .reopen: return "Open again"
        }
    }

    var hint: String {
        switch self {
        case .openTab: return "Shows the terminal of this agent (⌘O)"
        case .tryIt: return "Runs the agent's work in a terminal, so you can check it yourself"
        case .review: return "Shows what the agent changed"
        case .merge: return "Brings the branch into your main folder. You can also keep talking first."
        case .handOff: return "Gives this work to another agent"
        case .stop: return "Ends the agent and closes its tab"
        case .startNow: return "Starts this task without waiting"
        case .edit: return "Changes this task"
        case .remove: return "Removes this task from the list"
        case .reopen: return "Starts Claude again in this task's folder"
        }
    }
}
