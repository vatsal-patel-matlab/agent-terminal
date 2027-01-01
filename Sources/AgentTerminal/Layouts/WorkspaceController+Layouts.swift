import AgentCore
import AppKit

/// Saves the splits of the tab in front under a name, and opens them again.
extension WorkspaceController {
    /// On the Agents page no splits are in front.
    var maySaveLayout: Bool { !dashboardVisible }

    func presentSaveLayout() {
        guard let window, maySaveLayout, let layouts else { return }
        let root = model.selectedGroup.root
        let rows = model.selectedGroup.paneIDs().map { pane in
            SaveLayoutModel.Row(id: pane, title: model.title(of: pane), folder: folder(of: pane))
        }
        saveLayoutSheet.present(on: window, rows: rows, takenNames: Set(layouts.all.map(\.name))) { [weak self] name, rows in
            let saved = Dictionary(uniqueKeysWithValues: rows.map { row in
                (row.id, SavedPane(folder: row.folder, command: row.command))
            })
            let tree = SavedPaneTree(root) { saved[$0] ?? SavedPane(folder: "") }
            self?.changeLayouts { await $0.save(SavedLayout(name: name, tree: tree)) }
        }
    }

    /// A new tab group. The user wrote its commands when saving it, so they run at once.
    func openLayout(_ name: String) {
        guard let layout = layouts?.all.first(where: { $0.name == name }) else { return }
        guard let (group, panes) = layout.tree.opened() else {
            showGitNotice("\(name) has more than \(SavedPaneTree.maxPanes) terminals, so it was not opened.")
            return
        }
        dashboardVisible = false
        let moved = startSessions(panes)
        model.addGroup(group)
        refreshAfterUserFocus()
        focusTerminal()
        // A command for one folder can do harm in another.
        for pane in panes where !moved.contains(pane.id) {
            if let command = pane.saved.startCommand { typeStartCommand(command, in: pane.id) }
        }
        Log.layouts.info("layout opened panes=\(panes.count, privacy: .public)")
    }

    func deleteLayout(_ name: String) {
        Task {
            guard await askGit("Delete the layout \"\(name)\"?", detail: "Open tabs stay as they are.", button: "Delete") else { return }
            changeLayouts { await $0.delete(name) }
        }
    }

    private func changeLayouts(_ change: @escaping (LayoutLibrary) async -> Bool) {
        guard let layouts else { return }
        Task {
            guard await !change(layouts) else { return }
            _ = await askGit(
                "The layouts could not be changed.",
                detail: "This file could not be read or written, so it was left as it is:\n\n\(layouts.path)", button: nil
            )
        }
    }
}
