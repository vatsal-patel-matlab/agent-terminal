import AgentCore
import SwiftUI

/// The request that the agent waits for, with the whole command before Allow.
struct RequestDock: View {
    let request: HeldRequest
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions
    @FocusState private var writesReason: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch request.content {
            case .tool(let tool):
                toolAsk(tool)
            case .question(let form):
                QuestionDetailView(requestID: request.id, form: form, model: model.inbox, actions: questionActions)
                    .padding(-14)
                    .frame(maxHeight: 320)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(Theme.statusPermission).opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.paneRadius)
                .stroke(Color(Theme.statusPermission).opacity(0.35), lineWidth: 1)
        }
        .onAppear { model.syncInbox() }
        .onChange(of: request.id) { _, _ in model.syncInbox() }
    }

    @ViewBuilder
    private func toolAsk(_ tool: ToolRequest) -> some View {
        Text(heading(tool))
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color(Theme.statusPermission))
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(tool.parts.enumerated()), id: \.offset) { _, part in
                    partView(part)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 180)
        .fixedSize(horizontal: false, vertical: true)
        if model.denying {
            denyField
        } else {
            HStack(spacing: 8) {
                if tool.canAllow {
                    Button("Allow  ⌘↩", action: actions.allow)
                        .buttonStyle(DashboardButtonStyle(kind: .filled))
                        .disabled(model.allowLocked)
                        .accessibilityLabel("Allow: \(allowLabel(tool))")
                }
                Button("Deny  ⌘⌫", action: actions.deny)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
            }
        }
    }

    private var denyField: some View {
        HStack(spacing: 8) {
            TextField("What should it do instead? (optional)", text: $model.denyReason)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Color(Theme.window))
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .focused($writesReason)
                .onAppear { writesReason = true }
                .onExitCommand { model.denying = false }
                .onSubmit(actions.sendDeny)
                .accessibilityLabel("Reason")
            Button("Cancel") { model.denying = false }
                .buttonStyle(DashboardButtonStyle(kind: .quiet))
            Button("Deny", action: actions.sendDeny)
                .buttonStyle(DashboardButtonStyle(kind: .filled))
        }
    }

    private func heading(_ tool: ToolRequest) -> String {
        switch tool.toolName {
        case "Bash": return "Wants to run a command"
        case "Edit", "Write": return "Wants to change a file"
        default: return "Wants to use \(tool.toolName)"
        }
    }

    @ViewBuilder
    private func partView(_ part: ToolRequest.Part) -> some View {
        switch part {
        case .command(let text), .path(let text), .address(let text), .otherFields(let text):
            code(text)
        case .claudeSays(let text):
            Text(text).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
        case .removed(let text):
            code("- \(text)")
        case .added(let text):
            code("+ \(text)")
        }
    }

    private func code(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, design: .monospaced))
            .foregroundStyle(Color(Theme.text))
            .textSelection(.enabled)
    }

    private func allowLabel(_ tool: ToolRequest) -> String {
        if case .command(let command) = tool.parts.first { return command }
        return tool.toolName
    }

    private var questionActions: InboxActions {
        InboxActions(
            select: { _ in },
            allow: actions.allow,
            deny: actions.deny,
            sendDeny: {
                model.denyReason = model.inbox.denyReason
                actions.sendDeny()
            },
            sendAnswer: actions.sendAnswer,
            openTab: { actions.press(.openTab) },
            cancelDeny: {
                model.denying = false
                model.inbox.denying = false
            }
        )
    }
}
