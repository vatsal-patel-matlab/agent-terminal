import AgentCore
import SwiftUI

/// Arrows choose a file, Space stages it, Return goes to its lines, C to the message, Esc to the terminal.
/// Cmd+Delete discards after a question. Cmd+P does what the push button says.
struct ChangeListView: View {
    @ObservedObject var model: SourceControlModel
    let actions: SourceControlActions
    @FocusState private var isFocused: Bool

    static let rowHeight: CGFloat = 24
    static let headHeight: CGFloat = 28

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if model.isAgentWorking { agentNote }
                    ForEach(model.sections) { section in
                        head(section)
                        ForEach(section.items) { item in
                            ChangeRow(item: item, isSelected: item.scope == model.selected, actions: actions)
                        }
                    }
                    if model.changes.isEmpty, model.status.kind != .unknown { clean }
                    if !model.commits.isEmpty { commits }
                }
                .padding(.bottom, 6)
            }
            .onChange(of: model.selected) { scope in scroll.scrollTo(scope) }
        }
        .focusable()
        .hidesFocusRing()
        .focused($isFocused)
        .onMoveCommand(perform: move)
        .onListKeys([.return, .space, .delete, .escape, .o, .c, .p], isFocused: isFocused, action: press)
        .onChange(of: model.focusRequests) { _ in
            // After a sheet it still counts as focused, and only a real change moves the keyboard.
            isFocused = false
            Task { isFocused = true }
        }
        // The first request can come before there is a list.
        .onAppear { if model.focusRequests > 0 { isFocused = true } }
        .accessibilityLabel("Changed files")
    }

    private var agentNote: some View {
        Label("Claude is working here, so files can still change.", systemImage: "circle.dotted")
            .font(.system(size: 12)).foregroundStyle(Color(Theme.mutedText))
            .padding(.horizontal, SourceControlView.edge).frame(height: Self.headHeight)
    }

    private var clean: some View {
        HStack(spacing: 8) {
            Tile(symbol: "checkmark", size: 24, tint: Theme.statusDone)
            Text("No open changes").font(.system(size: 13, weight: .medium)).foregroundStyle(Color(Theme.text))
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.headHeight * 2)
    }

    private func head(_ section: ChangeSection) -> some View {
        SectionHead(title: section.title, count: section.files.count) {
            if section.kind == .unstaged {
                RowButton(symbol: "arrow.uturn.backward", label: "Discard all changes…") { actions.discard(section.items) }
            }
            if section.kind != .conflicts {
                RowButton(
                    symbol: section.kind == .staged ? "minus" : "plus", label: section.kind == .staged ? "Unstage all" : "Stage all"
                ) { actions.toggleStage(section.items) }
            }
        }
    }

    @ViewBuilder private var commits: some View {
        Button { model.showsCommits.toggle() } label: {
            SectionHead(title: "Commits", count: 0, isOpen: model.showsCommits) {
                let local = model.commits.filter(\.isLocal).count
                if model.sync != nil, local > 0 {
                    Text("\(local) not pushed").font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText))
                }
            }
        }
        .buttonStyle(.plain)
        .hoverFace(radius: 0)
        .accessibilityValue(model.showsCommits ? "Open" : "Closed")
        if model.showsCommits {
            ForEach(model.commits) { commit in
                CommitRow(
                    commit: commit, canUndo: commit.canUndo(isNewest: commit.id == model.commits.first?.id),
                    marksLocal: model.sync != nil, isSelected: model.selected == .commit(commit.id), actions: actions
                )
                .id(ReviewScope.commit(commit.id))
            }
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        let scopes = model.items.map(\.scope) + (model.showsCommits ? model.commits.map { .commit($0.id) } : [])
        guard !scopes.isEmpty, direction == .up || direction == .down else { return }
        guard let index = scopes.firstIndex(of: model.selected) else { return actions.select(scopes[0]) }
        actions.select(scopes[direction == .up ? max(0, index - 1) : min(scopes.count - 1, index + 1)])
    }

    private func press(_ key: ListKey, withCommand: Bool) -> Bool {
        switch (key, withCommand) {
        case (.return, true): actions.commit()
        case (.return, false): actions.focusDiff()
        case (.space, false):
            guard let item = model.selectedItem else { return false }
            actions.toggleStage([item])
        case (.delete, true):
            guard let item = model.selectedItem, item.kind == .unstaged else { return false }
            actions.discard([item])
        case (.escape, false): actions.leave()
        case (.p, true): actions.sync()
        case (.c, false): model.messageRequests += 1
        case (.o, true):
            guard let item = model.selectedItem else { return false }
            actions.open(item.file)
        default: return false
        }
        return true
    }
}

private struct SectionHead<Buttons: View>: View {
    let title: String
    let count: Int
    var isOpen: Bool?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 6) {
            if let isOpen {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).frame(width: 10)
            }
            Text(title)
            if count > 0 { Text("\(count)").monospacedDigit().fontWeight(.regular) }
            Spacer(minLength: 0)
            buttons
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color(Theme.mutedText))
        .padding(.leading, SourceControlView.edge)
        .padding(.trailing, 8)
        .frame(height: ChangeListView.headHeight)
        .contentShape(Rectangle())
    }
}
