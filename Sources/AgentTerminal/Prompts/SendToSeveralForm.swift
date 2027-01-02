import AgentCore
import SwiftUI

/// One prompt for the agents that the user ticks.
struct SendToSeveralForm: View {
    struct Agent: Identifiable {
        let id: PaneID
        let title: String
        let folder: String
        let status: AgentStatus
    }

    private static let rowHeight: CGFloat = 44
    private static let rowsShown = 6

    let agents: [Agent]
    let onSend: (String, [PaneID]) -> Void
    let onCancel: () -> Void
    @State private var text = ""
    @State private var chosen: Set<PaneID>

    init(agents: [Agent], onSend: @escaping (String, [PaneID]) -> Void, onCancel: @escaping () -> Void) {
        self.agents = agents
        self.onSend = onSend
        self.onCancel = onCancel
        _chosen = State(initialValue: Set(agents.filter(\.status.isReadyForPrompt).map(\.id)))
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var blocked: String? {
        if trimmedText.isEmpty { return "Write the prompt." }
        return chosen.isEmpty ? "Tick at least one agent." : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(symbol: "paperplane", title: "Send to Several Agents")
            PromptField(text: $text, takesFocus: true, onSubmit: send, onEscape: onCancel)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(agents) { row($0) }
                }
            }
            .frame(height: CGFloat(min(agents.count, Self.rowsShown)) * Self.rowHeight)
            HStack {
                Button("Cancel", action: onCancel)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                BlockedReason(text: blocked)
                Button(action: send) {
                    ButtonFace(title: chosen.count == 1 ? "Send to 1 Agent" : "Send to \(chosen.count) Agents", shortcut: "⌘↩")
                }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(blocked != nil)
            }
        }
        .foregroundStyle(Color(nsColor: Theme.text))
        .padding(22)
        .frame(width: 480)
        .background(Color(nsColor: Theme.raised))
    }

    private func row(_ agent: Agent) -> some View {
        Toggle(isOn: isChosen(agent.id)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.title)
                    .font(.system(size: 13))
                Text("\(statusText(agent.status))   \((agent.folder as NSString).abbreviatingWithTildeInPath)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.checkbox)
        .disabled(!agent.status.isReadyForPrompt && !agent.status.isMidTurn)
        .frame(height: Self.rowHeight)
    }

    private func statusText(_ status: AgentStatus) -> String {
        let name = status.displayText ?? ""
        if status.isReadyForPrompt { return name }
        return status.isMidTurn ? "\(name), goes to its queue" : "\(name), cannot take a prompt now"
    }

    private func isChosen(_ pane: PaneID) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(pane) },
            set: { isOn in if isOn { chosen.insert(pane) } else { chosen.remove(pane) } }
        )
    }

    private func send() {
        if blocked == nil { onSend(trimmedText, agents.map(\.id).filter(chosen.contains)) }
    }
}
