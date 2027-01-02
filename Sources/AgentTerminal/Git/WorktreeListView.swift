import AgentCore
import AppKit
import SwiftUI

/// One worktree as the lists show it. The views never talk to Git or AgentStore.
struct WorktreeRowModel: Equatable, Identifiable {
    var id: String
    var title: String
    var isMain: Bool
    var state: WorktreeState
    var step: BranchStep
    var tab: PaneID?
    var tabTitle: String?
    var hasAgent: Bool
    var changedCount: Int
    var canRemove: Bool
    var removeReason: String?
    var alsoChangedIn: String?
    var conflictFiles: [String] = []

    /// The project folder without changes has nothing on its way.
    var showsWay: Bool { !isMain || step.progress != .nothing }
}

struct WorktreeListActions {
    var newTask: () -> Void = {}
    var showChanges: (String) -> Void = { _ in }
    var goToTab: (PaneID) -> Void = { _ in }
    var next: (BranchAction, String) -> Void = { _, _ in }
}

@MainActor
final class WorktreeListModel: ObservableObject {
    @Published var rows: [WorktreeRowModel] = []
    @Published var chosen: String?
    @Published var shortcuts = ShortcutRules(changed: [:])
    /// Counts up when the list should get the keyboard.
    @Published var focusRequests = 0
    var actions = WorktreeListActions()
}

/// The main folder and every worktree, in the panel beside the terminals.
@MainActor
final class WorktreeListView: NSView {
    private let model = WorktreeListModel()
    private lazy var hosting = NSHostingView(rootView: WorktreeList(model: model))

    var actions: WorktreeListActions {
        get { model.actions }
        set { model.actions = newValue }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hosting.sizingOptions = []
        addSubview(hosting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(_ rows: [WorktreeRowModel]) {
        if rows != model.rows { model.rows = rows }
    }

    func showShortcuts(_ shortcuts: ShortcutRules) {
        model.shortcuts = shortcuts
    }

    func focus() {
        window?.makeFirstResponder(hosting)
        model.focusRequests += 1
    }

    override func layout() {
        super.layout()
        hosting.frame = bounds
    }
}

/// Arrows choose, Return shows the changes. Command with Return takes the next step, with O goes to the
/// terminal, and with Delete removes the worktree.
private struct WorktreeList: View {
    @ObservedObject var model: WorktreeListModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if model.rows.isEmpty { noFolder }
                    ForEach(model.rows) { row in
                        WorktreeCard(row: row, isChosen: isFocused && row.id == model.chosen, actions: model.actions)
                            .id(row.id)
                    }
                    if model.rows.count == 1 { explanation }
                    if !model.rows.isEmpty { newAgent(fillsWidth: true).padding(.top, 8) }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: model.chosen) { id in if let id { scroll.scrollTo(id) } }
        }
        .background(Color(Theme.surface(Theme.window)))
        .focusable()
        .hidesFocusRing()
        .focused($isFocused)
        .onMoveCommand(perform: move)
        .onListKeys([.return, .delete, .o], isFocused: isFocused, action: press)
        .onChange(of: model.focusRequests) { _ in
            isFocused = true
            if chosenRow == nil { model.chosen = model.rows.first?.id }
        }
        .accessibilityLabel("Worktrees")
    }

    private var noFolder: some View {
        EmptyPage(symbol: "arrow.triangle.branch", title: "No worktrees here", text: "Open a tab in a Git folder to see its worktrees.") {
            newAgent(fillsWidth: false)
        }
    }

    private func newAgent(fillsWidth: Bool) -> some View {
        Button(action: model.actions.newTask) {
            ButtonFace(title: "New agent", symbol: "plus", shortcut: model.shortcuts.shortcut(for: .newTask)?.symbols)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
        }
        .buttonStyle(DashboardButtonStyle(kind: .filled, fillsWidth: fillsWidth))
    }

    private var explanation: some View {
        Text("A worktree is a separate copy of the project on its own branch. Tick it for a new agent, or ask Claude to make one. Then agents cannot get in each other's way.")
            .font(.system(size: 12))
            .lineSpacing(3)
            .foregroundStyle(Color(Theme.mutedText))
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
    }

    private var chosenRow: WorktreeRowModel? { model.rows.first { $0.id == model.chosen } }

    private func move(_ direction: MoveCommandDirection) {
        guard !model.rows.isEmpty, direction == .up || direction == .down else { return }
        let index = model.rows.firstIndex { $0.id == model.chosen } ?? 0
        let next = direction == .up ? max(0, index - 1) : min(model.rows.count - 1, index + 1)
        model.chosen = model.rows[next].id
    }

    private func press(_ key: ListKey, withCommand: Bool) -> Bool {
        guard let row = chosenRow else { return false }
        switch (key, withCommand) {
        case (.return, false):
            model.actions.showChanges(row.id)
        case (.return, true):
            guard let action = row.step.action else { return false }
            model.actions.next(action, row.id)
        case (.delete, true) where row.canRemove && !row.isMain:
            model.actions.next(.remove, row.id)
        case (.o, true):
            guard let tab = row.tab else { return false }
            model.actions.goToTab(tab)
        default:
            return false
        }
        return true
    }
}
