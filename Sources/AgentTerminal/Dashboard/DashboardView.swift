import AgentCore
import AppKit
import SwiftUI

/// The Agents page: everyone on the left, the chosen one on the right.
struct DashboardView: View {
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions
    let reviewBox: ViewBox
    let terminalBox: ViewBox
    let browserBox: ViewBox
    @FocusState private var listFocused: Bool

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                // The list still takes the keys when it is empty and hidden.
                AgentRailView(model: model, actions: actions)
                    .frame(width: model.empty ? Theme.paneGap : geo.size.width < DashboardLook.narrowWidth
                        ? DashboardLook.narrowRailWidth : DashboardLook.railWidth)
                    .opacity(model.empty ? 0 : 1)
                    .accessibilityHidden(model.empty)
                    .clipped()
                    .focusable()
                    .hidesFocusRing()
                    .focused($listFocused)
                    .onMoveCommand(perform: move)
                    .onListKeys([.return, .delete], isFocused: listFocused) { key, withCommand in
                        key == .delete ? !withCommand && closeAgent() : enterTerminal()
                    }
                AgentDeskView(model: model, actions: actions, reviewBox: reviewBox, terminalBox: terminalBox, browserBox: browserBox)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(Theme.surface(Theme.raised)))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
                    .padding([.trailing, .bottom], Theme.paneGap)
            }
        }
        .background(Color(Theme.isSeeThrough ? .clear : Theme.window))
        .onChange(of: model.timesShown) { _ in listFocused = true }
    }

    private func move(_ direction: MoveCommandDirection) {
        let rows = model.rows
        guard !rows.isEmpty else { return }
        let index = rows.firstIndex(where: \.selected) ?? 0
        switch direction {
        case .up: actions.select(rows[max(0, index - 1)].id)
        case .down: actions.select(rows[min(rows.count - 1, index + 1)].id)
        default: break
        }
    }

    private func closeAgent() -> Bool {
        guard listFocused, !model.denying, let pane = model.selectedRow?.pane else { return false }
        actions.closeAgent(pane)
        return true
    }

    /// Return never allows anything. It only moves the cursor.
    private func enterTerminal() -> Bool {
        guard listFocused, !model.denying, model.selectedRow?.pane != nil else { return false }
        actions.enterTerminal()
        return true
    }
}
