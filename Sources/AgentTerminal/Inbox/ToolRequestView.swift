import AgentCore
import SwiftUI

extension ToolRequest {
    var heading: String {
        switch toolName {
        case "Bash": return "Wants to run a command"
        case "Edit", "Write": return "Wants to change a file"
        default: return "Wants to use \(toolName)"
        }
    }

    var symbol: String {
        switch toolName {
        case "Bash": return "terminal"
        case "Edit", "Write": return "pencil"
        default: return "hand.raised"
        }
    }

    /// For a list: the command, the name of the file, or the tool.
    var summary: String {
        switch parts.first {
        case .command(let command): return command
        case .path(let path): return (path as NSString).lastPathComponent
        default: return toolName
        }
    }
}

/// What Claude asks for, all of it, and then Allow and Deny. The inbox and the Agents page show the same one.
struct ToolRequestView: View {
    let tool: ToolRequest
    let place: String
    let maxContentHeight: CGFloat
    let allowLocked: Bool
    let denying: Bool
    @Binding var reason: String
    let actions: InboxActions
    @FocusState private var writesReason: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Tile(symbol: tool.symbol, tint: Theme.statusPermission)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.heading).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(Theme.text))
                    Text(place).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText)).lineLimit(1).truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content
            if let words { Text("Claude says: \(words)").font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText)) }
            if denying { denyField } else { buttons }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(border: Theme.statusPermission.withAlphaComponent(0.35))
    }

    /// Its own words can be wrong, so they are never among the facts.
    private var words: String? {
        let all = tool.parts.compactMap { part -> String? in
            if case .claudeSays(let text) = part { return text }
            return nil
        }
        return all.isEmpty ? nil : all.joined(separator: "\n")
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(tool.parts.enumerated()), id: \.offset) { _, part in partView(part) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: maxContentHeight)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(Theme.window), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
    }

    @ViewBuilder
    private func partView(_ part: ToolRequest.Part) -> some View {
        switch part {
        case .command(let text), .path(let text), .address(let text), .otherFields(let text): code(text, Theme.text)
        case .claudeSays: EmptyView()
        case .removed(let text): code("- \(text)", Theme.statusFailed)
        case .added(let text): code("+ \(text)", Theme.statusDone)
        }
    }

    private func code(_ text: String, _ color: NSColor) -> some View {
        Text(text)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Color(color))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if tool.canAllow {
                Button(action: actions.allow) { ButtonFace(title: "Allow", symbol: "checkmark", shortcut: "⌘↩") }
                    .buttonStyle(DashboardButtonStyle(kind: .filled))
                    .disabled(allowLocked)
                    .help(allowLocked ? "Locked for a moment after an answer, so a second press cannot allow this unseen" : "")
                    .accessibilityLabel("Allow: \(tool.summary)")
            }
            Button(action: actions.deny) { ButtonFace(title: "Deny", symbol: "xmark", shortcut: "⌘⌫") }
                .buttonStyle(DashboardButtonStyle(kind: .filled))
            Spacer(minLength: 0)
            Button(action: actions.openTab) { ButtonFace(title: "Terminal", symbol: "arrow.up.right", shortcut: "⌘O") }
                .buttonStyle(DashboardButtonStyle(kind: .quiet))
        }
    }

    private var denyField: some View {
        HStack(spacing: 8) {
            TextField("What should it do instead? (optional)", text: $reason)
                .font(.system(size: 13))
                .inputFace(height: 28)
                .focused($writesReason)
                .onAppear { writesReason = true }
                .onExitCommand(perform: actions.cancelDeny)
                .onSubmit(actions.sendDeny)
                .accessibilityLabel("Reason")
            Button("Cancel", action: actions.cancelDeny).buttonStyle(DashboardButtonStyle(kind: .quiet))
            Button(action: actions.sendDeny) { ButtonFace(title: "Deny", shortcut: "↩") }
                .buttonStyle(DashboardButtonStyle(kind: .filled))
        }
    }
}
