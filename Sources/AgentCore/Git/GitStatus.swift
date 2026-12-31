import Foundation

/// Reads `git status --porcelain=v2 --branch -z`. Broken output is unknown, never clean.
public struct GitStatus: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case ready, noBranch, noCommits, mergeInProgress, unknown
    }

    public var kind: Kind
    public var branch: String?
    public var commit: String?
    public var changedCount: Int
    public var newCount: Int
    public var conflictedFiles: [String]
    public var changedFiles: [String]
    public var renamedFrom: [String: String]
    public var isClean: Bool

    public init(
        kind: Kind, branch: String?, commit: String?, changedCount: Int, newCount: Int,
        conflictedFiles: [String], changedFiles: [String], renamedFrom: [String: String], isClean: Bool
    ) {
        self.kind = kind
        self.branch = branch
        self.commit = commit
        self.changedCount = changedCount
        self.newCount = newCount
        self.conflictedFiles = conflictedFiles
        self.changedFiles = changedFiles
        self.renamedFrom = renamedFrom
        self.isClean = isClean
    }

    /// New files do not count: Git merges next to them, and refuses by itself to overwrite one.
    public var hasChangedFiles: Bool? {
        kind == .unknown ? nil : changedCount > 0 || !conflictedFiles.isEmpty
    }

    public static let unknown = GitStatus(
        kind: .unknown, branch: nil, commit: nil, changedCount: 0, newCount: 0,
        conflictedFiles: [], changedFiles: [], renamedFrom: [:], isClean: false
    )

    public static func parse(_ data: Data) -> GitStatus {
        let records = GitNUL.records(in: data)
        if records.isEmpty { return .unknown }
        var headers = StatusHeaders()
        var body = StatusBody()
        var index = 0
        while index < records.count {
            let record = records[index]
            if record.hasPrefix("# ") {
                guard headers.take(record) else { return .unknown }
                index += 1
                continue
            }
            guard let consumed = body.take(record, next: index + 1 < records.count ? records[index + 1] : nil)
            else { return .unknown }
            index += consumed
        }
        guard headers.sawOID, headers.sawHead else { return .unknown }
        return headers.makeStatus(body: body)
    }
}

private struct StatusHeaders {
    var oid: String?
    var head: String?
    var sawOID = false
    var sawHead = false
    var initial = false
    var detached = false

    mutating func take(_ record: String) -> Bool {
        if record.hasPrefix("# branch.oid ") {
            let value = String(record.dropFirst("# branch.oid ".count))
            guard !value.isEmpty else { return false }
            sawOID = true
            if value == "(initial)" {
                initial = true
                oid = nil
            } else {
                oid = value
            }
            return true
        }
        if record.hasPrefix("# branch.head ") {
            let value = String(record.dropFirst("# branch.head ".count))
            guard !value.isEmpty else { return false }
            sawHead = true
            if value == "(detached)" {
                detached = true
                head = nil
            } else {
                head = value
            }
            return true
        }
        // Unknown headers, including upstream and ab, are ignored.
        return record.hasPrefix("# ")
    }

    func makeStatus(body: StatusBody) -> GitStatus {
        let kind: GitStatus.Kind
        if initial {
            kind = .noCommits
        } else if detached {
            kind = .noBranch
        } else {
            kind = .ready
        }
        let clean = body.changedCount == 0 && body.newCount == 0 && body.conflicted.isEmpty
        return GitStatus(
            kind: kind, branch: detached ? nil : head, commit: oid,
            changedCount: body.changedCount, newCount: body.newCount,
            conflictedFiles: body.conflicted, changedFiles: body.changedFiles,
            renamedFrom: body.renamedFrom, isClean: clean
        )
    }
}

private struct StatusBody {
    var changedCount = 0
    var newCount = 0
    var conflicted: [String] = []
    var changedFiles: [String] = []
    var renamedFrom: [String: String] = [:]

    /// Returns how many records this entry used, or nil if the entry is broken.
    mutating func take(_ record: String, next: String?) -> Int? {
        if record.hasPrefix("1 ") { return takeOrdinary(record) }
        if record.hasPrefix("2 ") { return takeRename(record, orig: next) }
        if record.hasPrefix("u ") { return takeUnmerged(record) }
        if record.hasPrefix("? ") { return takeUntracked(record) }
        if record.hasPrefix("! ") { return 1 }
        return nil
    }

    private mutating func takeOrdinary(_ record: String) -> Int? {
        guard let path = pathAfterFields(record, count: 8) else { return nil }
        changedCount += 1
        appendChanged(path)
        return 1
    }

    private mutating func takeRename(_ record: String, orig: String?) -> Int? {
        guard let path = pathAfterFields(record, count: 9), let orig, !orig.isEmpty else { return nil }
        changedCount += 1
        appendChanged(path)
        appendChanged(orig)
        renamedFrom[path] = orig
        return 2
    }

    private mutating func takeUnmerged(_ record: String) -> Int? {
        guard let path = pathAfterFields(record, count: 10) else { return nil }
        conflicted.append(path)
        appendChanged(path)
        return 1
    }

    private mutating func takeUntracked(_ record: String) -> Int? {
        let path = String(record.dropFirst(2))
        guard !path.isEmpty else { return nil }
        newCount += 1
        appendChanged(path)
        return 1
    }

    private mutating func appendChanged(_ path: String) {
        if !changedFiles.contains(path) {
            changedFiles.append(path)
        }
    }
}

/// Path is the remainder after `count` space-separated fields, so names may contain spaces.
private func pathAfterFields(_ record: String, count: Int) -> String? {
    var remaining = record[...]
    for _ in 0..<count {
        guard let space = remaining.firstIndex(of: " ") else { return nil }
        remaining = remaining[remaining.index(after: space)...]
        if remaining.isEmpty { return nil }
    }
    let path = String(remaining)
    return path.isEmpty ? nil : path
}
