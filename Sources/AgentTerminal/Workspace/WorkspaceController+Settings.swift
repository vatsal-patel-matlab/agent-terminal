import AgentCore
import AppKit

/// Every part of the workspace that follows the settings.
extension WorkspaceController {
    func settingsChanged(from old: AppSettings, to new: AppSettings) {
        Motion.isWanted = new.animates
        applyAppearance(from: old, to: new)
        // Icons that move now have to stop, or start again.
        if old.animates != new.animates { ThemedWindows.themeChanged() }
        applySidebar(from: old, to: new)
        applyMiniMap(from: old, to: new)
        if old.shortcuts != new.shortcuts { showShortcutKeys() }
        refreshUI()
    }

    /// Every button and tooltip that names the keys of an action.
    func showShortcutKeys() {
        let shortcuts = settings.shortcuts
        tabStrip.showShortcuts(shortcuts)
        gitPanel.shortcuts = shortcuts
        gitPanel.worktrees.showShortcuts(shortcuts)
        dashboard?.model.shortcuts = shortcuts
    }
}
