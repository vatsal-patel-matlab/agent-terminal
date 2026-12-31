import Foundation

/// Which folder belongs to a pane. Subagent events never move the folder.
public enum PaneFolderRule {
    public static func folder(
        agentRunning: Bool, lastMainCwd: String?, shellDirectory: String?
    ) -> String? {
        if agentRunning {
            if let lastMainCwd, !lastMainCwd.isEmpty { return lastMainCwd }
        }
        if let shellDirectory, !shellDirectory.isEmpty { return shellDirectory }
        return lastMainCwd
    }

    /// Only a main-agent event with a cwd updates the stored folder.
    public static func cwd(from event: HookEvent) -> String? {
        guard event.isMainAgent else { return nil }
        return event.workingDirectory
    }
}
