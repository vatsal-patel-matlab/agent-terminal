import AgentCore
import SwiftUI

struct InboxView: View {
    private static let listWidth: CGFloat = 300

    @ObservedObject var model: InboxModel
    let actions: InboxActions

    var body: some View {
        Group {
            if model.rows.isEmpty, model.notice == nil {
                EmptyPage(
                    symbol: "checkmark", title: "Nobody is waiting for you",
                    text: "When an agent asks a question or needs your permission, you answer it here.", tint: Theme.statusDone
                )
            } else {
                HStack(spacing: 0) {
                    list.frame(width: Self.listWidth)
                    Rectangle().fill(Color(Theme.hairline)).frame(width: 1)
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .foregroundStyle(Color(Theme.text))
        .background(Color(Theme.raised))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Waiting for you")
                Text("\(model.rows.count)").fontWeight(.regular)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Color(Theme.mutedText))
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.rows, id: \.self, content: rowView)
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.never)
            Hairline()
            HStack(spacing: 14) {
                KeyHint("↑↓", "Choose")
                KeyHint("esc", "Close")
            }
            .padding(.horizontal, 18)
            .frame(height: 40)
        }
        .background(Color(Theme.window))
    }

    private func rowView(_ row: InboxRow) -> some View {
        let isSelected = model.selected == row
        let look = look(of: row)
        return Button {
            actions.select(row)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Tile(symbol: look.symbol, tint: look.tint)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(title(of: row)).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(Theme.text)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(wait(of: row)).font(.system(size: 11).monospacedDigit()).foregroundStyle(Color(Theme.mutedText))
                    }
                    Text(summary(of: row))
                        .font(.system(size: 12))
                        .foregroundStyle(Color(Theme.mutedText))
                        .lineLimit(2)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(isSelected ? Theme.selectedTab : .clear), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title(of: row)), \(summary(of: row)), \(wait(of: row))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var detail: some View {
        if let notice = model.notice {
            EmptyPage(symbol: "checkmark", title: notice)
        } else if case .held(let id) = model.selected, let request = held(id) {
            ScrollView { requestView(request).padding(16) }
        } else if case .openTab = model.selected {
            EmptyPage(symbol: "terminal", title: "Answer in its terminal", text: "This agent waits for you in its own tab.") {
                Button(action: actions.openTab) { ButtonFace(title: "Open the tab", symbol: "arrow.up.right", shortcut: "⌘O") }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
            }
        }
    }

    @ViewBuilder
    private func requestView(_ request: HeldRequest) -> some View {
        switch request.content {
        case .tool(let tool):
            ToolRequestView(
                tool: tool, place: [model.placeOf(request.pane), tool.folder].compactMap { $0 }.joined(separator: "  ·  "),
                maxContentHeight: 320, allowLocked: model.allowLocked, denying: model.denying,
                reason: $model.denyReason, actions: actions
            )
        case .question(let form):
            QuestionDetailView(
                requestID: request.id, place: model.placeOf(request.pane), form: form, model: model, actions: actions
            )
        }
    }

    private func held(_ id: UUID) -> HeldRequest? { model.held.first { $0.id == id } }

    private func look(of row: InboxRow) -> (symbol: String, tint: NSColor) {
        guard case .held(let id) = row else { return ("arrow.up.right", Theme.statusPermission) }
        switch held(id)?.content {
        case .tool(let tool): return (tool.symbol, Theme.statusPermission)
        case .question, nil: return (QuestionDetailView.symbol, Theme.statusQuestion)
        }
    }

    private func title(of row: InboxRow) -> String {
        switch row {
        case .held(let id): return held(id).map { model.placeOf($0.pane) } ?? ""
        case .openTab(let pane): return model.placeOf(pane)
        }
    }

    private func summary(of row: InboxRow) -> String {
        guard case .held(let id) = row else { return "Waits in its tab" }
        switch held(id)?.content {
        case .tool(let tool): return tool.summary
        case .question(let form): return form.questions.first?.text ?? "Question"
        case nil: return ""
        }
    }

    private func wait(of row: InboxRow) -> String {
        guard case .held(let id) = row, let arrived = held(id)?.arrivedAt else { return "" }
        let seconds = max(0, Int(model.now.timeIntervalSince(arrived)))
        return seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m"
    }
}
