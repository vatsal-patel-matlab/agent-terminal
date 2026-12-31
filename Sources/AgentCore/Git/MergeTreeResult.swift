import Foundation

/// Reads `git merge-tree --write-tree --name-only -z`. Exit 0 clean, 1 conflict, else unknown.
public struct MergeTreeResult: Equatable, Sendable {
    public var conflict: Bool?
    public var files: [String]

    public init(conflict: Bool?, files: [String]) {
        self.conflict = conflict
        self.files = files
    }

    public static let unknown = MergeTreeResult(conflict: nil, files: [])

    public static func parse(exitCode: Int32, stdout: Data, timedOut: Bool) -> MergeTreeResult {
        if timedOut { return .unknown }
        if exitCode == 0 {
            return MergeTreeResult(conflict: false, files: [])
        }
        if exitCode != 1 { return .unknown }
        let records = GitNUL.recordsKeepingEmpty(in: stdout)
        // First record is the tree oid. File names follow until the empty record before messages.
        var files: [String] = []
        for record in records.dropFirst() {
            if record.isEmpty { break }
            files.append(record)
        }
        return MergeTreeResult(conflict: true, files: files)
    }
}
