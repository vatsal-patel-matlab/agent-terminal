import AgentCore
import SwiftUI

/// One worktree in two lines: its name with what comes next, and how far it is. A click shows its changes.
struct WorktreeCard: View {
    let row: WorktreeRowModel
    let isChosen: Bool
    let actions: WorktreeListActions

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: row.isMain ? "folder" : "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(Color(Theme.mutedText))
                .frame(width: 14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(Theme.text))
                    .lineLimit(1).truncationMode(.middle)
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(isUrgent ? Theme.statusPermission : Theme.mutedText))
                    .fixedSize(horizontal: false, vertical: true)
                    .help(row.conflictFiles.joined(separator: "\n"))
                if let also = row.alsoChangedIn {
                    Label(also, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11)).foregroundStyle(Color(Theme.statusPermission))
                }
            }
            Spacer(minLength: 0)
            if let action = row.step.action, action != .remove {
                NextStepButton(action: action, press: { actions.next(action, row.id) }, isSmall: true)
            }
            moreMenu
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 9)
        .background(isChosen ? Color(Theme.selection) : hovering ? Color(Theme.hover) : .clear)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(Rectangle())
        .onTapGesture { actions.showChanges(row.id) }
        .onHover { hovering = $0 }
        .contextMenu { menuItems }
        .help(row.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.title), \(text)")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }

    private var isUrgent: Bool { row.state == .conflict || row.state == .needsYou }

    private var text: String {
        guard row.isMain else { return row.step.text }
        return row.showsWay ? "Project folder, \(row.step.text.prefix(1).lowercased() + row.step.text.dropFirst())" : "Project folder"
    }

    private var moreMenu: some View {
        Menu { menuItems } label: {
            Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .foregroundStyle(Color(Theme.mutedText))
        .accessibilityLabel("More for \(row.title)")
    }

    @ViewBuilder private var menuItems: some View {
        Button("Show Changes") { actions.showChanges(row.id) }
        if let tab = row.tab {
            Button("Go to Terminal") { actions.goToTab(tab) }
        } else if row.step.action != .startClaude {
            Button(BranchAction.startClaude.title) { actions.next(.startClaude, row.id) }
        }
        if !row.isMain {
            Divider()
            Button(row.canRemove ? BranchAction.remove.title : "Cannot delete: \(row.removeReason ?? "not possible now")") {
                actions.next(.remove, row.id)
            }
            .disabled(!row.canRemove)
        }
    }
}
