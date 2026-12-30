import AgentCore
import SwiftUI

struct InboxView: View {
    @ObservedObject var model: InboxModel
    let actions: InboxActions

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: 280)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: Theme.window))
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.rows.isEmpty {
                Text("Nobody is waiting for you.")
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                    .padding(16)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.rows, id: \.self) { row in
                            rowView(row)
                        }
                    }
                }
            }
        }
    }

    private func rowView(_ row: InboxRow) -> some View {
        let selected = model.selected == row
        return Button {
            actions.select(row)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title(of: row))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(nsColor: Theme.text))
                Text(subtitle(of: row))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? Color(nsColor: Theme.selectedTab) : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken(of: row))
    }

    @ViewBuilder
    private var detail: some View {
        if let notice = model.notice {
            Text(notice).padding(20)
        } else if case .held(let id) = model.selected, let request = model.held.first(where: { $0.id == id }) {
            RequestDetailView(request: request, model: model, actions: actions)
        } else if case .openTab = model.selected {
            VStack(alignment: .leading, spacing: 12) {
                Text("Open the tab to answer.")
                Button("Open tab", action: actions.openTab)
            }
            .padding(20)
        } else {
            Text("Nobody is waiting for you.")
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .padding(20)
        }
    }

    private func title(of row: InboxRow) -> String {
        switch row {
        case .held(let id):
            guard let request = model.held.first(where: { $0.id == id }) else { return "" }
            return model.placeOf(request.pane)
        case .openTab(let pane):
            return model.placeOf(pane)
        }
    }

    private func subtitle(of row: InboxRow) -> String {
        switch row {
        case .held(let id):
            guard let request = model.held.first(where: { $0.id == id }) else { return "" }
            return summary(request) + "  " + wait(request.arrivedAt)
        case .openTab:
            return "Open tab"
        }
    }

    private func spoken(of row: InboxRow) -> String {
        "\(title(of: row)), \(subtitle(of: row))"
    }

    private func summary(_ request: HeldRequest) -> String {
        switch request.content {
        case .tool(let tool):
            if case .command(let command) = tool.parts.first { return "Run: \(command)" }
            return tool.toolName
        case .question(let form):
            return form.questions.first?.text ?? "Question"
        }
    }

    private func wait(_ arrived: Date) -> String {
        let seconds = max(0, Int(model.now.timeIntervalSince(arrived)))
        return seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m"
    }
}
