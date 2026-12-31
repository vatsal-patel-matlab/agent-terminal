import AgentCore
import Foundation

/// Folders and titles the monitor needs. The workspace owns the real values.
@MainActor
protocol GitPaneSource: AnyObject {
    func shellDirectory(for pane: PaneID) -> String?
    func tabTitle(for pane: PaneID) -> String
    func isOpen(_ pane: PaneID) -> Bool
}
