import AgentCore
import SwiftUI

/// The request that the agent waits for, with the whole command before Allow.
struct RequestDock: View {
    let request: HeldRequest
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions

    var body: some View {
        Group {
            switch request.content {
            case .tool(let tool):
                ToolRequestView(
                    tool: tool, place: tool.folder ?? "", maxContentHeight: 180, allowLocked: model.allowLocked,
                    denying: model.denying, reason: $model.denyReason, actions: requestActions
                )
            case .question(let form):
                ScrollView {
                    QuestionDetailView(
                        requestID: request.id, place: model.detail?.name ?? "", form: form, model: model.inbox,
                        actions: requestActions
                    )
                }
                .scrollIndicators(.never)
                .frame(maxHeight: 400)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { model.syncInbox() }
        .onChange(of: request.id) { _ in model.syncInbox() }
    }

    private var requestActions: InboxActions {
        InboxActions(
            select: { _ in },
            allow: actions.allow,
            deny: actions.deny,
            sendDeny: actions.sendDeny,
            sendAnswer: actions.sendAnswer,
            openTab: { actions.press(.openTab) },
            cancelDeny: { model.denying = false }
        )
    }
}
