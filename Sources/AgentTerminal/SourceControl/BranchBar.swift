import AgentCore
import SwiftUI

/// Which branch this is, and one button that brings it and the remote together.
struct BranchBar: View {
    @ObservedObject var model: SourceControlModel
    let actions: SourceControlActions

    /// More would not fit on the screen. The others can be typed in the terminal.
    private static let shownBranches = 25
    /// Room for the hover fill around the branch name, which stays on the page edge.
    private static let menuInset: CGFloat = 6

    var body: some View {
        HStack(spacing: 4) {
            branchMenu
            Spacer(minLength: 4)
            if let busy = model.busy {
                ProgressView().controlSize(.mini)
                Text(busy).font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText)).fixedSize()
            } else if let sync = model.sync {
                syncButton(sync)
            }
            moreMenu
        }
        .padding(.leading, SourceControlView.edge - Self.menuInset)
        .padding(.trailing, 6)
        .frame(maxHeight: .infinity)
    }

    private var branchMenu: some View {
        Menu {
            ForEach(model.branches.prefix(Self.shownBranches), id: \.self) { branch in
                Button { actions.switchBranch(branch) } label: {
                    if branch == model.status.branch { Label(branch, systemImage: "checkmark") } else { Text(branch) }
                }
            }
            Divider()
            Button("New Branch…", action: actions.newBranch)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.branch").font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText))
                Text(name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(Theme.mutedText))
            }
            .foregroundStyle(Color(Theme.text))
            .padding(.horizontal, Self.menuInset)
            .frame(height: 26)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .hoverFace()
        .help(model.status.branch.map { "\($0)\nSwitch to another branch" } ?? "Switch to a branch")
        .accessibilityLabel("Branch \(name)")
    }

    private var name: String { model.status.kind == .unknown ? "…" : GitBarText.stateOrBranch(model.status) }

    @ViewBuilder
    private func syncButton(_ sync: SyncStep) -> some View {
        let isQuiet = sync == .upToDate(remote: sync.remote)
        Button(action: actions.sync) {
            HStack(spacing: 5) {
                Image(systemName: symbol(sync)).font(.system(size: 10, weight: .semibold))
                Text(sync.title)
            }
        }
        .buttonStyle(DashboardButtonStyle(kind: isQuiet ? .quiet : .filled, isSmall: true))
        .help(sync.hint(branch: model.status.branch ?? "") + "  (⌘P)")
        .accessibilityHint(sync.hint(branch: model.status.branch ?? ""))
    }

    private func symbol(_ sync: SyncStep) -> String {
        switch sync {
        case .publish, .push: return "arrow.up"
        case .pull: return "arrow.down"
        case .diverged: return "arrow.up.arrow.down"
        case .upToDate: return "arrow.clockwise"
        }
    }

    private var moreMenu: some View {
        Menu {
            if let next = model.nextStep {
                Button(next.title) { actions.next(next) }
                Divider()
            }
            Button("Stage All Changes") { actions.toggleStage(items(.unstaged)) }.disabled(model.changes.unstaged.isEmpty)
            Button("Unstage All") { actions.toggleStage(items(.staged)) }.disabled(model.changes.staged.isEmpty)
            Button("Discard All Changes…") { actions.discard(items(.unstaged)) }.disabled(model.changes.unstaged.isEmpty)
            Divider()
            Button("Fetch", action: actions.fetch).disabled(model.sync == nil)
            Button("Show Whole Branch") { actions.select(.allChanges) }
        } label: {
            Image(systemName: "ellipsis").frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .foregroundStyle(Color(Theme.mutedText))
        .hoverFace()
        .accessibilityLabel("More Git actions")
    }

    private func items(_ kind: ChangeSection.Kind) -> [ChangeItem] {
        model.sections.first { $0.kind == kind }?.items ?? []
    }
}
