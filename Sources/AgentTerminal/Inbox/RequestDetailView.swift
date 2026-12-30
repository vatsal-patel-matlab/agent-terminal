import AgentCore
import SwiftUI

struct RequestDetailView: View {
    let request: HeldRequest
    @ObservedObject var model: InboxModel
    let actions: InboxActions

    var body: some View {
        switch request.content {
        case .tool(let tool):
            toolBody(tool)
        case .question(let form):
            QuestionDetailView(requestID: request.id, form: form, model: model, actions: actions)
        }
    }

    private func toolBody(_ tool: ToolRequest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(heading(tool)).font(.headline)
            Text(model.placeOf(request.pane)).foregroundStyle(.secondary)
            if let folder = tool.folder { Text(folder).font(.system(.body, design: .monospaced)) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(tool.parts.enumerated()), id: \.offset) { _, part in
                        partView(part)
                    }
                }
            }
            if model.denying {
                denyField
            } else {
                buttons(tool)
            }
        }
        .padding(20)
    }

    private var denyField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reason (optional)")
            TextField("Reason", text: $model.denyReason)
                .textFieldStyle(.roundedBorder)
                .onSubmit(actions.sendDeny)
            HStack {
                Button("Cancel", action: actions.cancelDeny)
                Button("Deny", action: actions.sendDeny)
            }
        }
    }

    private func buttons(_ tool: ToolRequest) -> some View {
        HStack {
            Button("Open tab", action: actions.openTab)
            Spacer()
            Button("Deny…", action: actions.deny)
            if tool.canAllow {
                Button("Allow", action: actions.allow)
                    .disabled(model.allowLocked)
                    .accessibilityLabel("Allow: \(allowLabel(tool))")
            }
        }
    }

    @ViewBuilder
    private func partView(_ part: ToolRequest.Part) -> some View {
        switch part {
        case .command(let text), .path(let text), .address(let text):
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        case .claudeSays(let text):
            Text("Claude says: \(text)").foregroundStyle(.secondary)
        case .removed(let text):
            Text("- \(text)").font(.system(.body, design: .monospaced)).foregroundStyle(.red).textSelection(.enabled)
        case .added(let text):
            Text("+ \(text)").font(.system(.body, design: .monospaced)).foregroundStyle(.green).textSelection(.enabled)
        case .otherFields(let text):
            Text(text).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        }
    }

    private func heading(_ tool: ToolRequest) -> String {
        switch tool.toolName {
        case "Bash": return "Claude wants to run a command"
        case "Edit", "Write": return "Claude wants to change a file"
        default: return "Claude wants to use \(tool.toolName)"
        }
    }

    private func allowLabel(_ tool: ToolRequest) -> String {
        if case .command(let command) = tool.parts.first {
            return String(command.prefix(100))
        }
        return tool.toolName
    }
}
