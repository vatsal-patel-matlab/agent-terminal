import AgentCore
import SwiftUI

/// One agent: who it is, and its own terminal with Claude in it.
struct AgentDeskView: View {
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions
    let reviewBox: ViewBox
    let terminalBox: ViewBox
    let browserBox: ViewBox

    var body: some View {
        if let detail = model.detail {
            VStack(alignment: .leading, spacing: 0) {
                DeskHeader(model: model, detail: detail, actions: actions)
                Hairline()
                page(detail)
            }
        } else {
            welcome
        }
    }

    @ViewBuilder
    private func page(_ detail: DashboardDetail) -> some View {
        if model.shownPage != .conversation {
            if detail.request != nil { WaitingBar { actions.showPage(.conversation) } }
            ViewBoxView(box: model.shownPage == .browser ? browserBox : reviewBox)
                // Another box is another view, not a change of this one.
                .id(model.shownPage)
        } else if let task = detail.task {
            WaitingTaskView(task: task)
        } else {
            ViewBoxView(box: terminalBox)
                .padding(.horizontal, DashboardLook.terminalPadding)
                .padding(.vertical, 8)
                .background(Color(Theme.terminal))
            if detail.hasNotices { dock(detail) }
        }
    }

    /// What Claude does not show itself. The terminal has the whole page when there is nothing.
    private func dock(_ detail: DashboardDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = detail.healthNote, detail.request == nil {
                HealthLine(note: note, limit: detail.limit, onContinue: actions.continueAtReset)
            }
            if let request = detail.request {
                RequestDock(request: request, model: model, actions: actions)
            }
            if !detail.queue.isEmpty { QueuedMessages(detail: detail, actions: actions) }
        }
        .frame(maxWidth: DashboardLook.readingWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.vertical, 12)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(DashboardModel.emptyMessage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(Theme.text))
            Text("Give Claude a task in your project folder, or in a separate copy when several work at once. Its terminal, its changes and the commit are on this page.")
                .font(.system(size: 13)).lineSpacing(3)
                .foregroundStyle(Color(Theme.mutedText))
                .frame(maxWidth: 420, alignment: .leading)
            Button("New agent  ⇧⌘N", action: actions.newTask)
                .buttonStyle(DashboardButtonStyle(kind: .accent)).padding(.top, 6)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The question itself, with its whole command, is on the terminal page.
private struct WaitingBar: View {
    let onAnswer: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill").accessibilityHidden(true)
            Text("This agent waits for your answer")
            Spacer()
            Button("Answer", action: onAnswer).buttonStyle(DashboardButtonStyle(kind: .filled))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Color(Theme.statusPermission))
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.vertical, 8)
        .background(Color(Theme.statusPermission).opacity(0.1))
    }
}

private struct WaitingTaskView: View {
    let task: DashboardTaskNote

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(task.text)
                    .font(.system(size: 15, weight: .medium))
                    .lineSpacing(4)
                    .foregroundStyle(Color(Theme.text))
                    .textSelection(.enabled)
                Text(task.reason)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Theme.mutedText))
            }
            .frame(maxWidth: DashboardLook.readingWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(DashboardLook.deskPadding)
        }
    }
}

private struct HealthLine: View {
    let note: String
    let limit: LimitContinue.State?
    let onContinue: (Bool) -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(note)
            if let limit, let title = limit.button(now: Date()) {
                Spacer()
                Button(title) { onContinue(!limit.isWaiting) }
                    .buttonStyle(DashboardButtonStyle(kind: limit.isWaiting ? .quiet : .filled))
                    .accessibilityLabel(limit.spokenButton(now: Date()) ?? title)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(Theme.statusPermission))
    }
}
