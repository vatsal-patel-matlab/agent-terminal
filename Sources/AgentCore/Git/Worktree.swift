import Foundation

public struct WorktreeInfo: Equatable, Sendable {
    public var path: String
    public var head: String?
    public var branch: String?
    public var isMain: Bool
    public var isLocked: Bool
    public var isDetached: Bool
    public var isMissing: Bool

    public init(
        path: String, head: String?, branch: String?, isMain: Bool,
        isLocked: Bool, isDetached: Bool, isMissing: Bool
    ) {
        self.path = path
        self.head = head
        self.branch = branch
        self.isMain = isMain
        self.isLocked = isLocked
        self.isDetached = isDetached
        self.isMissing = isMissing
    }
}

/// Reads `git worktree list --porcelain -z`. The first entry is the main folder.
public enum WorktreeList {
    public static func parse(_ data: Data) -> [WorktreeInfo]? {
        let records = GitNUL.recordsKeepingEmpty(in: data)
        if records.isEmpty { return nil }
        var worktrees: [WorktreeInfo] = []
        var current: WorktreeDraft?
        for record in records {
            if record.isEmpty {
                if let current {
                    guard let built = current.build(isMain: worktrees.isEmpty) else { return nil }
                    worktrees.append(built)
                }
                current = nil
                continue
            }
            if record.hasPrefix("worktree ") {
                if current != nil { return nil }
                let path = String(record.dropFirst("worktree ".count))
                guard !path.isEmpty else { return nil }
                current = WorktreeDraft(path: path)
                continue
            }
            guard var draft = current else { return nil }
            guard draft.take(record) else { return nil }
            current = draft
        }
        if let current {
            guard let built = current.build(isMain: worktrees.isEmpty) else { return nil }
            worktrees.append(built)
        }
        return worktrees.isEmpty ? nil : worktrees
    }
}

public enum WorktreeState: Equatable, Sendable {
    case unknown, working, needsYou, conflict, notCommitted, ready, nothingToMerge

    public var label: String {
        switch self {
        case .unknown: return "Unknown"
        case .working: return "Working"
        case .needsYou: return "Needs you"
        case .conflict: return "Conflict"
        case .notCommitted: return "Not committed"
        case .ready: return "Ready"
        case .nothingToMerge: return "Nothing to merge"
        }
    }
}

public enum WorktreeStateRule {
    /// First match wins: Unknown, Working/Needs you from AgentStatus, Conflict, Not committed, Ready, Nothing to merge.
    public static func state(
        gitError: Bool, folderMissing: Bool, agent: AgentStatus,
        conflict: Bool?, dirty: Bool?, commitsAhead: Int?
    ) -> WorktreeState {
        if gitError || folderMissing { return .unknown }
        if agent.isWaitingOrAsking || agent == .failed { return .needsYou }
        if agent == .working { return .working }
        guard let conflict else { return .unknown }
        if conflict { return .conflict }
        guard let dirty else { return .unknown }
        if dirty { return .notCommitted }
        guard let commitsAhead else { return .unknown }
        if commitsAhead > 0 { return .ready }
        return .nothingToMerge
    }
}

private struct WorktreeDraft {
    var path: String
    var head: String?
    var branch: String?
    var locked = false
    var detached = false
    var missing = false
    var bare = false

    mutating func take(_ record: String) -> Bool {
        if record.hasPrefix("HEAD ") {
            head = String(record.dropFirst("HEAD ".count))
            return head?.isEmpty == false
        }
        if record.hasPrefix("branch ") {
            branch = shortBranch(String(record.dropFirst("branch ".count)))
            return branch?.isEmpty == false
        }
        if record == "detached" {
            detached = true
            return true
        }
        if record == "locked" || record.hasPrefix("locked ") {
            locked = true
            return true
        }
        if record == "prunable" || record.hasPrefix("prunable ") {
            missing = true
            return true
        }
        if record == "bare" {
            bare = true
            return true
        }
        // Future attributes are ignored so a newer Git does not break the list.
        return true
    }

    func build(isMain: Bool) -> WorktreeInfo? {
        if path.isEmpty { return nil }
        return WorktreeInfo(
            path: path, head: head, branch: detached ? nil : branch, isMain: isMain,
            isLocked: locked, isDetached: detached || (branch == nil && !bare), isMissing: missing
        )
    }
}

private func shortBranch(_ ref: String) -> String {
    let prefix = "refs/heads/"
    if ref.hasPrefix(prefix) { return String(ref.dropFirst(prefix.count)) }
    return ref
}

extension GitNUL {
    /// Worktree records end with an empty line, which is an extra NUL in `-z` output.
    public static func recordsKeepingEmpty(in data: Data) -> [String] {
        if data.isEmpty { return [] }
        var records: [String] = []
        var start = data.startIndex
        for index in data.indices where data[index] == 0 {
            records.append(decode(data[start..<index]))
            start = data.index(after: index)
        }
        if start < data.endIndex {
            records.append(decode(data[start..<data.endIndex]))
        }
        return records
    }
}
