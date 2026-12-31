import AgentCore
import AppKit
import SwiftUI

/// The field to talk to the agent. Return sends, Shift+Return makes a new line.
struct ComposerView: View {
    @ObservedObject var model: DashboardModelView
    let detail: DashboardDetail
    let delivery: MessageDelivery
    let actions: DashboardActions
    let focus: FocusState<DashboardFocus?>.Binding

    var body: some View {
        if delivery == .openTheTab {
            HStack(spacing: 12) {
                Text("Claude stopped with an error. Go on in its tab.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Theme.text))
                Spacer()
                Button("Open tab") { actions.press(.openTab) }
                    .buttonStyle(DashboardButtonStyle(kind: .filled))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                field
                Text(model.messageProblem ?? hint)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(model.messageProblem == nil ? Theme.mutedText : Theme.statusPermission))
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(placeholder, text: draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineSpacing(3)
                .lineLimit(1 ... 10)
                .foregroundStyle(Color(DashboardLook.bright))
                .focused(focus, equals: .message)
                .onKeyPress(keys: [.return], phases: .down, action: pressReturn)
                .onSubmit(actions.sendMessage)
                .onExitCommand { focus.wrappedValue = .list }
                .padding(.vertical, 6)
                .accessibilityLabel("Message to \(detail.name)")
            Button(delivery == .now ? "Send" : "Add", action: actions.sendMessage)
                .buttonStyle(DashboardButtonStyle(kind: isEmpty ? .quiet : .accent))
                .disabled(isEmpty)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(Color(Theme.window))
        .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.paneRadius)
                .stroke(Color(focus.wrappedValue == .message ? Theme.accent : Theme.hairline), lineWidth: 1)
        }
    }

    private var draft: Binding<String> {
        Binding(get: { model.drafts[detail.id] ?? "" }, set: {
            model.drafts[detail.id] = $0
            model.messageProblem = nil
        })
    }

    private var isEmpty: Bool {
        draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var placeholder: String {
        delivery == .now ? "Ask something, or give the next task" : "Add the next task"
    }

    private var hint: String {
        delivery == .now
            ? "Same agent, same branch. Nothing is merged until you say so."
            : "Goes out by itself when the agent has finished this turn."
    }

    private func pressReturn(_ key: KeyPress) -> KeyPress.Result {
        guard key.modifiers.contains(.shift) else { return .ignored }
        NSApp.sendAction(#selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), to: nil, from: nil)
        return .handled
    }
}

/// Messages that wait for the agent, with the same queue as in its tab.
struct QueuedMessages: View {
    let detail: DashboardDetail
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(detail.queueNote ?? "Next")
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
            ForEach(detail.queue) { message in
                HStack(spacing: 8) {
                    Text(message.text).foregroundStyle(Color(Theme.text)).lineLimit(1)
                    Spacer(minLength: 0)
                    if message.isSending {
                        Text("Sending").foregroundStyle(Color(Theme.mutedText))
                    } else {
                        Button { actions.removeMessage(message.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 10)).frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color(Theme.mutedText))
                        .accessibilityLabel("Remove: \(message.text)")
                    }
                }
                .frame(minHeight: 26)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14)
    }
}
