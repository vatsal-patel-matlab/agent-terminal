import AgentCore
import AppKit

/// The one place that gives a kind of change its colour. The letter beside it says the same.
enum ChangeLook {
    static func color(_ change: ChangedFile.Change) -> NSColor {
        switch change {
        case .modified: return Theme.statusPermission
        case .added, .untracked: return Theme.statusDone
        case .deleted, .conflicted: return Theme.statusFailed
        case .renamed: return Theme.statusQuestion
        }
    }
}
