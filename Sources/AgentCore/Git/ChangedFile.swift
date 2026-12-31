import Foundation

/// One row of the change list: a file, and what happened to it.
public struct ChangedFile: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case modified, added, deleted, renamed, untracked, conflicted }

    public var path: String
    public var oldPath: String?
    public var change: Change
    /// The id of the staged content. A commit is refused when it is no longer the one on screen.
    public var stagedID: String?
    public var added: Int?
    public var removed: Int?

    public init(
        path: String, oldPath: String? = nil, change: Change, stagedID: String? = nil, added: Int? = nil, removed: Int? = nil
    ) {
        self.path = path
        self.oldPath = oldPath
        self.change = change
        self.stagedID = stagedID
        self.added = added
        self.removed = removed
    }

    public var name: String { (path as NSString).lastPathComponent }
    public var folder: String { (path as NSString).deletingLastPathComponent }

    /// A renamed file is two paths for Git.
    public var allPaths: [String] { [path] + [oldPath].compactMap { $0 } }
}

extension ChangedFile.Change {
    /// The letters that Git and every editor use.
    public var letter: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .renamed: return "R"
        case .untracked: return "U"
        case .conflicted: return "!"
        }
    }

    public var word: String {
        switch self {
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .untracked: return "New, not in Git yet"
        case .conflicted: return "Conflict"
        }
    }

    init?(letter: Character) {
        switch letter {
        case "M", "T": self = .modified
        case "A": self = .added
        case "D": self = .deleted
        case "R", "C": self = .renamed
        default: return nil
        }
    }
}

/// What the next commit contains, and what it does not. A partly staged file is in both lists.
public struct ChangeList: Equatable, Sendable {
    public var conflicts: [ChangedFile] = []
    public var staged: [ChangedFile] = []
    public var unstaged: [ChangedFile] = []

    public init(conflicts: [ChangedFile] = [], staged: [ChangedFile] = [], unstaged: [ChangedFile] = []) {
        self.conflicts = conflicts
        self.staged = staged
        self.unstaged = unstaged
    }

    public var isEmpty: Bool { conflicts.isEmpty && staged.isEmpty && unstaged.isEmpty }

    /// Adds the line counts of `git diff --numstat -z`.
    public mutating func count(staged stagedCounts: Data, unstaged unstagedCounts: Data) {
        Self.add(stagedCounts, to: &staged)
        Self.add(unstagedCounts, to: &unstaged)
    }

    private static func add(_ numstat: Data, to files: inout [ChangedFile]) {
        let counts = LineCounts.parse(numstat)
        for index in files.indices {
            guard let count = counts[files[index].path] else { continue }
            files[index].added = count.added
            files[index].removed = count.removed
        }
    }
}

enum LineCounts {
    /// `added TAB removed TAB path NUL`. A rename has an empty path, then the old and the new one.
    static func parse(_ data: Data) -> [String: (added: Int, removed: Int)] {
        let records = GitNUL.records(in: data)
        var result: [String: (added: Int, removed: Int)] = [:]
        var index = 0
        while index < records.count {
            let fields = records[index].split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            index += 1
            guard fields.count == 3 else { continue }
            var path = String(fields[2])
            if path.isEmpty {
                guard index + 1 < records.count else { break }
                path = records[index + 1]
                index += 2
            }
            // Binary files have "-" instead of numbers.
            if let added = Int(fields[0]), let removed = Int(fields[1]) { result[path] = (added, removed) }
        }
        return result
    }
}
