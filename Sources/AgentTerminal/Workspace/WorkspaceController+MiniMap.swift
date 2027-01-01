import AgentCore
import AppKit

extension WorkspaceController {
    func toggleMiniMap() { settings.update { $0.showsMiniMap.toggle() } }

    func applyMiniMap(from old: AppSettings, to new: AppSettings) {
        guard old.showsMiniMap != new.showsMiniMap else { return }
        sessions.values.forEach { $0.view.showsMiniMap = new.showsMiniMap }
    }
}
