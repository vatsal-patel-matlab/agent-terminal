import AgentCore
import SwiftUI

/// Messages that wait for the agent, with the same queue as in its tab.
struct QueuedMessages: View {
    let detail: DashboardDetail
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(detail.queueNote ?? "Sent next, when it is done")
                    .foregroundStyle(Color(detail.queueNote == nil ? Theme.mutedText : Theme.statusPermission))
                Spacer()
                if detail.queue.first?.maybeSent == true {
                    Button("Send again", action: actions.sendAgain).buttonStyle(DashboardButtonStyle(kind: .quiet))
                } else if detail.queueNote == nil {
                    Button("Pause", action: actions.pauseQueue).buttonStyle(DashboardButtonStyle(kind: .quiet))
                } else {
                    Button("Resume", action: actions.resumeQueue).buttonStyle(DashboardButtonStyle(kind: .filled))
                }
            }
            ForEach(Array(detail.queue.enumerated()), id: \.element.id) { index, message in
                HStack(spacing: 10) {
                    Text("\(index + 1)").monospacedDigit().foregroundStyle(Color(Theme.mutedText)).accessibilityHidden(true)
                    Text(message.text).foregroundStyle(Color(Theme.text)).lineLimit(1).help(message.text)
                    Spacer(minLength: 0)
                    if message.isSending {
                        Text("Sending").foregroundStyle(Color(Theme.mutedText))
                    } else {
                        Button { actions.removeMessage(message.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 10)).frame(width: 24, height: 24).hoverFace()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(Theme.mutedText))
                        .help("Remove from the queue")
                        .accessibilityLabel("Remove: \(message.text)")
                    }
                }
                .frame(minHeight: 26)
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .card()
    }
}
