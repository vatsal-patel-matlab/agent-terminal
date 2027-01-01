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
        let sheetModel = SaveLayoutModel(rows: rows, takenNames: Set(layouts.all.map(\.name)))
        let form = SaveLayoutForm(
            model: sheetModel,
            onSave: { [weak self] in
                self?.formSheet.close()
                let saved = Dictionary(uniqueKeysWithValues: sheetModel.rows.map { row in
                    (row.id, SavedPane(folder: row.folder, command: row.command))
                })
                let tree = SavedPaneTree(root) { saved[$0] ?? SavedPane(folder: "") }
                let layout = SavedLayout(name: sheetModel.trimmedName, tree: tree)
                self?.changeSaved(layouts, noun: "layout") { await $0.save(layout) }
            },
            onCancel: { [weak self] in self?.formSheet.close() }
        )
        formSheet.present(form, on: window)
    }

    /// A new tab group. The user wrote its commands when saving it, so they run at once.
    func openLayout(_ name: String) {
        guard let layout = layouts?.all.first(where: { $0.name == name }) else { return }
        open(layout.tree, name: name)
    }

    /// Empty terminals in the folder of the tab in front.
    func openPreset(_ preset: LayoutPreset) {
        open(preset.tree(folder: directoryForNewPane()), name: preset.name)
    }

    private func open(_ tree: SavedPaneTree, name: String) {
        guard let (group, panes) = tree.opened() else {
            showGitNotice("\(name) has more than \(SavedPaneTree.maxPanes) terminals, so it was not opened.")
            return
        }
        // The user wants to see all of it.
        leaveZenMode()
        isFocusMode = false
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
        deleteSaved(name, from: layouts, noun: "layout", detail: "Open tabs stay as they are.")
    }
}
