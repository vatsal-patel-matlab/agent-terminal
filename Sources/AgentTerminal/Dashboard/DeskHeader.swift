import AgentCore
import SwiftUI

/// Who it is, its pages, and how far its branch is.
struct DeskHeader: View {
    @ObservedObject var model: DashboardModelView
    let detail: DashboardDetail
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                title
                Spacer(minLength: 0)
                buttons
            }
            if detail.worktree != nil || model.showsBrowser {
                HStack(spacing: 14) {
                    tabs
                    if let worktree = detail.worktree { way(worktree) }
                    Spacer(minLength: 0)
                    if let action = detail.worktree?.step.action, action != .startClaude {
                        NextStepButton(action: action, press: actions.nextStep, shortcut: "⇧⌘M").fixedSize()
                    }
                }
            }
            if !detail.neighbours.isEmpty { neighbours }
        }
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A conflict always says what it is, even when the page is narrow.
    private var hasConflict: Bool { detail.worktree?.state == .conflict }

    private var title: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusMarkIcon(mark: detail.mark, size: 16).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(Theme.text))
                HStack(spacing: 0) {
                    Text(detail.mark.word).foregroundStyle(Color(detail.mark.color))
                    if let context = detail.context {
                        Text("  ·  ").foregroundStyle(Color(Theme.mutedText))
                        ContextLabel(context: context)
                    }
                    Text("  ·  \(detail.meta)").foregroundStyle(Color(Theme.mutedText))
                }
                .font(.system(size: 12))
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var tabs: some View {
        PageTabs(items: pages, selected: model.shownPage, select: actions.showPage)
            .help(model.showsBrowser ? "⇧⌘R shows the changes, ⇧⌘B the browser" : "⇧⌘R switches between them")
    }

    private var pages: [PageTabs<DeskPage>.Item] {
        let changes = PageTabs<DeskPage>.Item(id: .changes, title: "Changes", count: detail.worktree?.changedCount ?? 0)
        let conversation = PageTabs<DeskPage>.Item(id: .conversation, title: detail.task == nil ? "Claude" : "Task")
        return (detail.hasConversation ? [conversation] : []) + (detail.worktree != nil ? [changes] : [])
            + (model.showsBrowser ? [.init(id: .browser, title: "Browser")] : [])
    }

    private var neighbours: some View {
        HStack(spacing: 10) {
            Label(
                "\(detail.neighbours.joined(separator: ", ")) \(detail.neighbours.count == 1 ? "works" : "work") in this folder too, so changes get mixed.",
                systemImage: "exclamationmark.triangle"
            )
            .font(.system(size: 12)).foregroundStyle(Color(Theme.statusPermission))
            .fixedSize(horizontal: false, vertical: true)
            Button(DashboardAction.moveToCopy.title) { actions.press(.moveToCopy) }
                .buttonStyle(DashboardButtonStyle(kind: .filled)).fixedSize()
                .help(DashboardAction.moveToCopy.hint)
        }
    }

    @ViewBuilder
    private func way(_ worktree: WorktreeRowModel) -> some View {
        if hasConflict {
            Label(worktree.step.text, systemImage: "exclamationmark.triangle")
                .font(.system(size: 12)).foregroundStyle(Color(Theme.statusPermission)).lineLimit(1)
                .help(worktree.conflictFiles.joined(separator: "\n"))
        } else if worktree.showsWay, !worktree.step.stations.isEmpty {
            BranchTrack(stations: worktree.step.stations)
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(detail.controls.shown, id: \.self) { action in
                Button { actions.press(action) } label: { label(action) }
                    .buttonStyle(DashboardButtonStyle(kind: action == .startNow || action == .reopen ? .filled : .quiet))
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
        .fixedSize()
    }

    private func label(_ action: DashboardAction) -> some View {
        HStack(spacing: 5) {
            Text(action.title)
            if let symbol = action.symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
        }
    }
}
