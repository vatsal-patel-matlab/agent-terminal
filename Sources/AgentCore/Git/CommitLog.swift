import Foundation

public struct CommitEntry: Equatable, Sendable, Identifiable {
    public var id: String
    public var parents: [String]
    public var author: String
    public var date: Date
    public var subject: String
    /// No remote has it yet.
    public var isLocal: Bool

    public var shortID: String { String(id.prefix(GitLimits.shortCommitLength)) }

    /// Only the newest commit, never a merge, the first one, or one that others may have.
    public func canUndo(isNewest: Bool) -> Bool { isNewest && isLocal && parents.count == 1 }
}

public enum CommitLog {
    /// Fields end with the unit separator, records with NUL.
    public static let format = "%H%x1f%P%x1f%an%x1f%at%x1f%s"

    public static func parse(_ data: Data, local: Set<String>) -> [CommitEntry] {
        GitNUL.records(in: data).compactMap { record in
            let fields = record.split(separator: "\u{1f}", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 5, !fields[0].isEmpty, let seconds = TimeInterval(fields[3]) else { return nil }
            return CommitEntry(
                id: fields[0], parents: fields[1].split(separator: " ").map(String.init), author: fields[2],
                date: Date(timeIntervalSince1970: seconds), subject: fields[4], isLocal: local.contains(fields[0])
            )
        }
    }
}
