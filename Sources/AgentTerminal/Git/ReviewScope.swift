import AgentCore

/// Which changes the diff shows.
enum ReviewScope: Hashable {
    /// Everything of this branch, compared with where it goes.
    case allChanges
    /// Everything since the last commit.
    case notCommitted
    case staged(String)
    case unstaged(String)
    case conflict(String)
    case commit(String)

    /// The one file it is about.
    var file: String? {
        switch self {
        case .staged(let path), .unstaged(let path), .conflict(let path): return path
        case .allChanges, .notCommitted, .commit: return nil
        }
    }

    /// What a block of this diff can do. Only here does the diff match what Git would take.
    var hunkAction: String? {
        switch self {
        case .staged: return "Unstage block"
        case .unstaged: return "Stage block"
        case .allChanges, .notCommitted, .conflict, .commit: return nil
        }
    }
}
