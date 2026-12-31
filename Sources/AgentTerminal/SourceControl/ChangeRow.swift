import AgentCore
import SwiftUI

/// One file: its name first, its folder dimmed, and what can be done with it under the pointer.
struct ChangeRow: View {
    let item: ChangeItem
    let isSelected: Bool
    let actions: SourceControlActions
    @State private var hovering = false

    private var file: ChangedFile { item.file }

    var body: some View {
        HStack(spacing: 7) {
            Text(file.change.letter)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(ChangeLook.color(file.change)))
                .frame(width: 12)
            Text(VisibleText.show(file.name))
                .strikethrough(file.change == .deleted)
                .foregroundStyle(Color(Theme.text))
                .layoutPriority(1)
            Text(VisibleText.show(file.folder))
                .font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText)).truncationMode(.head)
            Spacer(minLength: 0)
            if hovering || isSelected { buttons } else { counts }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .modifier(ListRowFace(isSelected: isSelected, hovering: $hovering) { actions.select(item.scope) })
        .contextMenu { menu }
        .help(([file.change.word, file.path] + (file.oldPath.map { ["Was \($0)"] } ?? [])).map(VisibleText.show).joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(file.change.word), \(VisibleText.show(file.path))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { actions.select(item.scope) }
        .accessibilityAction(named: item.stageTitle) { actions.toggleStage([item]) }
    }

    @ViewBuilder private var counts: some View {
        if let added = file.added, let removed = file.removed {
            HStack(spacing: 5) {
                if added > 0 { Text(verbatim: "+\(added)").foregroundStyle(Color(Theme.statusDone)) }
                if removed > 0 { Text(verbatim: "−\(removed)").foregroundStyle(Color(Theme.statusFailed)) }
            }
            .font(.system(size: 11).monospacedDigit()).fixedSize()
        }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            if item.kind == .unstaged {
                RowButton(symbol: "arrow.uturn.backward", label: "Discard…  ⌘⌫") { actions.discard([item]) }
            }
            RowButton(
                symbol: item.kind == .staged ? "minus" : item.kind == .conflicts ? "checkmark" : "plus",
                label: "\(item.stageTitle)  Space"
            ) { actions.toggleStage([item]) }
        }
    }

    @ViewBuilder private var menu: some View {
        Button(item.stageTitle) { actions.toggleStage([item]) }
        if item.kind == .unstaged { Button("Discard Changes…") { actions.discard([item]) } }
        Divider()
        if file.change != .deleted {
            Button("Open") { actions.open(file) }
            Button("Show in Finder") { actions.reveal(file) }
        }
        Button("Copy Path") { actions.copyPath(file) }
    }
}

struct CommitRow: View {
    let commit: CommitEntry
    let canUndo: Bool
    let marksLocal: Bool
    let isSelected: Bool
    let actions: SourceControlActions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "arrow.up").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color(Theme.mutedText)).frame(width: 12)
                .opacity(marksLocal && commit.isLocal ? 1 : 0).help("Not pushed yet")
            Text(VisibleText.show(commit.subject)).foregroundStyle(Color(Theme.text))
            Spacer(minLength: 4)
            if canUndo, hovering || isSelected {
                Button("Undo") { actions.undo(commit) }
                    .buttonStyle(.plain).foregroundStyle(Color(Theme.accentText))
                    .help("Takes this commit back. Its changes stay, staged.")
            } else {
                Text(commit.date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                    .font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText)).fixedSize()
            }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .modifier(ListRowFace(isSelected: isSelected, hovering: $hovering) { actions.select(.commit(commit.id)) })
        .contextMenu { if canUndo { Button("Undo Commit") { actions.undo(commit) } } }
        .help("\(commit.shortID)  \(VisibleText.show(commit.author))\n\(VisibleText.show(commit.subject))")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { actions.select(.commit(commit.id)) }
    }
}

/// Every row of this page: same height, same edges, same colours for the pointer and the choice.
private struct ListRowFace: ViewModifier {
    let isSelected: Bool
    @Binding var hovering: Bool
    let press: () -> Void

    func body(content: Content) -> some View {
        content
            .padding(.leading, SourceControlView.edge)
            .padding(.trailing, 8)
            .frame(height: ChangeListView.rowHeight)
            .background(isSelected ? Color(Theme.selection) : hovering ? Color(Theme.hover) : .clear)
            .contentShape(Rectangle())
            .onTapGesture(perform: press)
            .onHover { hovering = $0 }
    }
}

struct RowButton: View {
    let symbol: String
    let label: String
    let press: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: press) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                .frame(width: 20, height: 20)
                .background(hovering ? Color(Theme.selectedTab) : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(hovering ? Theme.text : Theme.mutedText))
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
