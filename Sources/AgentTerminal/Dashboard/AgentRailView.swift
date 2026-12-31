import AgentCore
import SwiftUI

/// Everyone at a glance: who needs you, who works, what waits.
struct AgentRailView: View {
    @ObservedObject var model: DashboardModelView
    let actions: DashboardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if model.continueBanner { continueLine }
            list
            if !model.empty {
                Button(action: actions.newTask) {
                    HStack {
                        Text("New agent")
                        Spacer()
                        Text("⇧⌘N").foregroundStyle(Color(Theme.mutedText))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(RailButtonStyle())
                .padding(12)
                .help("Starts another agent with its own branch")
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(headline)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(model.summary.needsYouCount > 0 ? Theme.statusPermission : Theme.text))
                .lineLimit(1)
            Spacer()
            if !model.empty { groupMenu }
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    /// The one thing to know, not four numbers.
    private var headline: String {
        let summary = model.summary
        if summary.needsYouCount > 0 {
            return summary.needsYouCount == 1 ? "1 needs you" : "\(summary.needsYouCount) need you"
        }
        if summary.working > 0 { return "\(summary.working) working" }
        return model.empty ? "Agents" : "All quiet"
    }

    private var groupMenu: some View {
        Menu {
            Picker("Group by", selection: Binding(get: { model.grouping }, set: actions.group)) {
                ForEach(DashboardGrouping.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Text("By \(model.grouping.title.lowercased())").font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .foregroundStyle(Color(Theme.mutedText))
        .fixedSize()
        .accessibilityLabel("Group by \(model.grouping.title)")
    }

    private var continueLine: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.continueCount == 1 ? "1 task waited for the app to open." : "\(model.continueCount) tasks waited for the app to open.")
                .font(.system(size: 12))
                .foregroundStyle(Color(Theme.mutedText))
            Button("Continue", action: actions.continueWaiting)
                .buttonStyle(DashboardButtonStyle(kind: .filled))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(model.sections) { section in
                    sectionHead(section)
                    ForEach(section.rows) { row in
                        AgentRowView(row: row, actions: actions)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
        }
        .onHover { model.pointerOverList = $0 }
    }

    private func sectionHead(_ section: DashboardSection) -> some View {
        HStack(spacing: 6) {
            Text(section.title).foregroundStyle(Color(Theme.mutedText))
            Text(section.countText).foregroundStyle(Color(Theme.mutedText).opacity(0.7))
            Spacer()
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 4)
        .contextMenu {
            if model.grouping != .status {
                Button("Stop all in this group…") { actions.stopGroup(section.id) }
            } else if section.id == DashboardModel.finishedTitle {
                Button("Clear finished tasks", action: actions.clearFinished)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// As wide as the rail, with its text at the sides.
private struct RailButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13))
            .foregroundStyle(Color(Theme.text))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
    }
}
