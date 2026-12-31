import AgentCore
import AppKit
import SwiftUI

enum DashboardFocus: Hashable {
    case list
    case message
}

/// The Agents page: everyone on the left, the chosen one on the right.
struct DashboardView: View {
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions
    @FocusState private var focus: DashboardFocus?

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                AgentRailView(model: model, actions: actions)
                    .frame(width: geo.size.width < DashboardLook.narrowWidth
                        ? DashboardLook.narrowRailWidth : DashboardLook.railWidth)
                    .focusable()
                    .focusEffectDisabled()
                    .focused($focus, equals: .list)
                    .onMoveCommand(perform: move)
                    .onKeyPress(.return) { writeToSelected() }
                AgentDeskView(model: model, actions: actions, focus: $focus)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(Theme.raised))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.paneRadius))
                    .padding([.trailing, .bottom], Theme.paneGap)
            }
        }
        .background(Color(Theme.window))
        .onChange(of: focus) { _, now in model.isWriting = now == .message }
        .onChange(of: model.timesShown) { _, _ in focus = .list }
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

    /// Return never allows anything. It only moves the cursor.
    private func writeToSelected() -> KeyPress.Result {
        guard focus == .list, let delivery = model.detail?.delivery, delivery != .openTheTab else { return .ignored }
        focus = .message
        return .handled
    }
}
