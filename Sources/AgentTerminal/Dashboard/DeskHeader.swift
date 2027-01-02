import AgentCore
import SwiftUI

/// Who it is, its pages, and how far its branch is.
struct DeskHeader: View {
    @ObservedObject var model: DashboardModelView
    let detail: DashboardDetail
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                title.layoutPriority(1)
                Spacer(minLength: 0)
                pulse
                buttons
            }
            if detail.worktree != nil || model.showsBrowser {
                HStack(spacing: 14) {
                    tabs
                    if let worktree = detail.worktree { way(worktree) }
                    Spacer(minLength: 0)
                    if let action = detail.worktree?.step.action, action != .startClaude {
                        NextStepButton(action: action, press: actions.nextStep, shortcut: model.shortcuts.shortcut(for: .nextStep)?.symbols).fixedSize()
                    }
                }
            }
            if !detail.neighbours.isEmpty { neighbours }
        }
        .padding(.horizontal, DashboardLook.deskPadding)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A conflict always says what it is, even when the page is narrow.
    private var hasConflict: Bool { detail.worktree?.state == .conflict }

    private var title: some View {
        HStack(spacing: 12) {
            StatusTile(mark: detail.mark, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(detail.name)
                    .font(.system(size: 16, weight: .semibold))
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
        .help("\(detail.name)\n\(detail.meta)")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// Only where there is room for it.
    @ViewBuilder private var pulse: some View {
        if let row = model.selectedRow, row.showsPulse {
            ViewThatFits(in: .horizontal) {
                PulseView(slots: row.pulse, live: row.mark == .status(.working)).frame(width: 170)
                Color.clear.frame(width: 0, height: 0)
            }
        }
    }

    private var tabsHint: String {
        let changes = model.shortcuts.hint("Changes", for: .changes)
        return model.showsBrowser ? "\(changes), \(model.shortcuts.hint("Browser", for: .browser))" : changes
    }

    private var tabs: some View {
        PageTabs(items: pages, selected: model.shownPage, select: actions.showPage)
            .help(tabsHint)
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
                .help(DashboardAction.moveToCopy.hint(model.shortcuts))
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
                    .buttonStyle(DashboardButtonStyle(kind: action == .startNow || action == .reopen ? .accent : .filled))
                    .help(action.hint(model.shortcuts))
                    .popover(isPresented: action == .tryIt ? $model.showsTryIt : .constant(false), arrowEdge: .bottom) {
                        TryItView(model: model, folder: detail.folder, onRun: actions.runTry)
                    }
            }
            if !detail.controls.more.isEmpty {
                Menu {
                    ForEach(detail.controls.more, id: \.self) { action in
                        Button { actions.press(action) } label: { Label(action.title, systemImage: action.symbol) }.help(action.hint(model.shortcuts))
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .foregroundStyle(Color(Theme.mutedText))
                .hoverFace()
                .accessibilityLabel("More")
            }
        }
        .fixedSize()
    }

    private func label(_ action: DashboardAction) -> some View {
        ButtonFace(title: action.title, symbol: action.symbol)
    }
}
