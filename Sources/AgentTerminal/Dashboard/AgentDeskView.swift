import AgentCore
import SwiftUI

/// One agent: who it is, the conversation, what it asks, and the field to answer.
struct AgentDeskView: View {
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions
    let focus: FocusState<DashboardFocus?>.Binding

    var body: some View {
        if let detail = model.detail {
            VStack(alignment: .leading, spacing: 0) {
                DeskHeader(model: model, detail: detail, actions: actions)
                Hairline()
                if let task = detail.task {
                    WaitingTaskView(task: task)
                } else {
                    conversation(detail)
                    dock(detail)
                }
            }
        } else {
            welcome
        }
    }

    private func conversation(_ detail: DashboardDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if detail.turns.isEmpty {
                    Text("Nothing asked yet. Write what this agent should do.")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(Theme.mutedText))
                }
                ForEach(detail.turns) { TurnView(turn: $0) }
            }
            .frame(maxWidth: DashboardLook.readingWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, DashboardLook.deskPadding)
            .padding(.vertical, 26)
        }
        .defaultScrollAnchor(.bottom)
        .id(detail.id)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// What needs an answer never scrolls away.
    private func dock(_ detail: DashboardDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = detail.healthNote, detail.request == nil { HealthLine(note: note) }
            if let request = detail.request {
                RequestDock(request: request, model: model, actions: actions)
            }
            if !detail.queue.isEmpty { QueuedMessages(detail: detail, actions: actions) }
            if let delivery = detail.delivery {
                ComposerView(model: model, detail: detail, delivery: delivery, actions: actions, focus: focus)
                    .id(detail.id)
            }
        }
        .frame(maxWidth: DashboardLook.readingWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.top, 8)
        .padding(.bottom, 20)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(DashboardModel.emptyMessage)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color(DashboardLook.bright))
            Text("It works on its own branch. You can talk to it here, run its work yourself, and merge only if you want to.")
                .font(.system(size: 14))
                .lineSpacing(4)
                .foregroundStyle(Color(Theme.mutedText))
                .frame(maxWidth: 440, alignment: .leading)
            Button("New agent  ⇧⌘N", action: actions.newTask)
                .buttonStyle(DashboardButtonStyle(kind: .accent))
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct DeskHeader: View {
    @ObservedObject var model: DashboardModelView
    let detail: DashboardDetail
    let actions: DashboardActions

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                title.fixedSize()
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 12) {
                title
                buttons
            }
        }
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                StatusMarkView(mark: detail.mark).frame(width: 16, height: 16).accessibilityHidden(true)
                Text(detail.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(DashboardLook.bright))
                Text(detail.mark.word)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(Theme.mutedText))
            }
            Text(detail.meta)
                .font(.system(size: 12))
                .foregroundStyle(Color(Theme.mutedText))
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(detail.controls.shown, id: \.self) { action in
                Button(action.title) { actions.press(action) }
                    .buttonStyle(DashboardButtonStyle(kind: action == .tryIt || action == .startNow || action == .reopen ? .filled : .quiet))
                    .help(action.hint)
                    .popover(isPresented: action == .tryIt ? $model.showsTryIt : .constant(false), arrowEdge: .bottom) {
                        TryItView(model: model, folder: detail.folder, onRun: actions.runTry)
                    }
            }
            if !detail.controls.more.isEmpty {
                Menu {
                    ForEach(detail.controls.more, id: \.self) { action in
                        Button(action.title) { actions.press(action) }.help(action.hint)
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 28, height: 28)
                .accessibilityLabel("More")
            }
        }
    }
}

/// Runs the work in a terminal, so the user can check it.
private struct TryItView: View {
    @ObservedObject var model: DashboardModelView
    let folder: String
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try it yourself").font(.system(size: 13, weight: .semibold))
            TextField("npm run dev", text: $model.tryCommand)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Color(Theme.window))
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
                .onSubmit(onRun)
                .accessibilityLabel("Command")
            Text("Runs in a new tab, in this agent's folder:\n\(folder)\nLeave it empty for just a terminal. The command is remembered for this project.")
                .font(.system(size: 12))
                .foregroundStyle(Color(Theme.mutedText))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(model.tryCommand.isEmpty ? "Open terminal" : "Run", action: onRun)
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
            }
        }
        .foregroundStyle(Color(Theme.text))
        .padding(16)
        .frame(width: 340)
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
                    .foregroundStyle(Color(DashboardLook.bright))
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

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            Text(note)
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(Theme.statusPermission))
    }
}
