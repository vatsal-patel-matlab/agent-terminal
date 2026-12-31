import Foundation

public struct DiffFile: Equatable, Sendable {
    public enum Change: Equatable, Sendable { case added, modified, deleted, renamed }

    public var path: String
    public var oldPath: String?
    public var change: Change
    public var added: Int
    public var removed: Int
    public var isBinary: Bool
    public var byteSize: Int?
    public var hunks: [DiffHunk]
    public var startsFolded: Bool

    public init(
        path: String, oldPath: String?, change: Change, added: Int, removed: Int,
        isBinary: Bool, byteSize: Int?, hunks: [DiffHunk], startsFolded: Bool
    ) {
        self.path = path
        self.oldPath = oldPath
        self.change = change
        self.added = added
        self.removed = removed
        self.isBinary = isBinary
        self.byteSize = byteSize
        self.hunks = hunks
        self.startsFolded = startsFolded
    }
}

public struct DiffHunk: Equatable, Sendable {
    public var header: String
    public var lines: [DiffLine]

    public init(header: String, lines: [DiffLine]) {
        self.header = header
        self.lines = lines
    }
}

public struct DiffLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case context, added, removed }

    public var kind: Kind
    public var oldNumber: Int?
    public var newNumber: Int?
    public var text: String

    public init(kind: Kind, oldNumber: Int?, newNumber: Int?, text: String) {
        self.kind = kind
        self.oldNumber = oldNumber
        self.newNumber = newNumber
        self.text = text
    }
}

public enum DiffParser {
    public static let foldAfterChangedLines = GitLimits.foldAfterChangedLines
    public static let maxBytes = GitLimits.maxOutputBytes

    public static func parse(_ text: String) -> [DiffFile] {
        var files: [DiffFile] = []
        var current: FileDraft?
        var hunk: HunkDraft?
        for raw in textLines(text) {
            if raw.hasPrefix("diff --git ") {
                finishHunk(&hunk, into: &current)
                if let current { files.append(current.build()) }
                current = FileDraft.start(raw)
                continue
            }
            guard current != nil else { continue }
            if hunk != nil, isHunkBody(raw) {
                hunk?.take(raw)
                continue
            }
            if raw.hasPrefix("@@ ") {
                finishHunk(&hunk, into: &current)
                hunk = HunkDraft.start(raw)
                continue
            }
            finishHunk(&hunk, into: &current)
            current?.takeHeader(raw)
        }
        finishHunk(&hunk, into: &current)
        if let current { files.append(current.build()) }
        return files
    }

    /// A new file, which `git diff` leaves out: every line is added.
    public static func newFile(path: String, content: Data) -> DiffFile {
        var draft = FileDraft(path: path, oldPath: nil, change: .added)
        draft.isBinary = content.prefix(binaryCheckBytes).contains(0)
        if !content.isEmpty, !draft.isBinary {
            var lines = textLines(String(decoding: content, as: UTF8.self))
            if lines.last == "" { lines.removeLast() }
            var hunk = HunkDraft(header: "@@ -0,0 +1,\(lines.count) @@", oldNumber: 0, newNumber: 1)
            lines.forEach { hunk.take("+" + $0) }
            draft.hunks = [hunk.build()]
        }
        return draft.build()
    }

    /// Reads `diff --name-status --no-renames -z`: a letter, then a path.
    public static func fileList(_ data: Data) -> [DiffFile] {
        let records = GitNUL.records(in: data)
        return stride(from: 0, to: records.count - 1, by: 2).map { index in
            let change: DiffFile.Change = switch records[index] {
            case "A": .added
            case "D": .deleted
            default: .modified
            }
            return FileDraft(path: records[index + 1], oldPath: nil, change: change).build()
        }
    }

    /// Git looks for a zero byte in the same part of a file.
    private static let binaryCheckBytes = 8000

    /// Swift reads a Windows line end as one character, so the text is split by bytes.
    static func textLines(_ text: String) -> [String] {
        text.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { line in
            String(Substring(line.last == UInt8(ascii: "\r") ? line.dropLast() : line))
        }
    }

    private static func isHunkBody(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        return first == " " || first == "+" || first == "-" || first == "\\"
    }

    private static func finishHunk(_ hunk: inout HunkDraft?, into file: inout FileDraft?) {
        guard let done = hunk else { return }
        file?.hunks.append(done.build())
        hunk = nil
    }
}

private struct FileDraft {
    var path: String
    var oldPath: String?
    var change: DiffFile.Change = .modified
    var isBinary = false
    var hunks: [DiffHunk] = []

    static func start(_ line: String) -> FileDraft {
        let paths = GitQuotedPath.diffGitPaths(line)
        return FileDraft(path: paths?.new ?? "", oldPath: paths?.old)
    }

    mutating func takeHeader(_ line: String) {
        if line.hasPrefix("new file mode") { change = .added }
        if line.hasPrefix("deleted file mode") { change = .deleted }
        if line.hasPrefix("rename from ") {
            oldPath = GitQuotedPath.unquote(String(line.dropFirst("rename from ".count)))
            change = .renamed
        }
        if line.hasPrefix("rename to ") {
            path = GitQuotedPath.unquote(String(line.dropFirst("rename to ".count)))
            change = .renamed
        }
        if line.hasPrefix("copy from ") {
            oldPath = GitQuotedPath.unquote(String(line.dropFirst("copy from ".count)))
            change = .renamed
        }
        if line.hasPrefix("copy to ") {
            path = GitQuotedPath.unquote(String(line.dropFirst("copy to ".count)))
            change = .renamed
        }
        if let old = GitQuotedPath.headerPath(line, prefix: "--- ") {
            if old == "/dev/null" { change = .added } else if change != .renamed { oldPath = old }
        }
        if let new = GitQuotedPath.headerPath(line, prefix: "+++ ") {
            if new == "/dev/null" { change = .deleted } else { path = new }
        }
        if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
            isBinary = true
        }
    }

    func build() -> DiffFile {
        let added = hunks.reduce(0) { $0 + $1.lines.filter { $0.kind == .added }.count }
        let removed = hunks.reduce(0) { $0 + $1.lines.filter { $0.kind == .removed }.count }
        let shownPath = VisibleText.show(path)
        let shownOld = oldPath.map(VisibleText.show)
        return DiffFile(
            path: shownPath, oldPath: shownOld == shownPath ? nil : shownOld, change: change,
            added: added, removed: removed, isBinary: isBinary, byteSize: nil, hunks: hunks,
            startsFolded: added + removed > DiffParser.foldAfterChangedLines
        )
    }
}

private struct HunkDraft {
    var header: String
    var lines: [DiffLine] = []
    var oldNumber: Int
    var newNumber: Int

    static func start(_ line: String) -> HunkDraft? {
        guard let numbers = parseHeader(line) else { return nil }
        return HunkDraft(header: line, oldNumber: numbers.old, newNumber: numbers.new)
    }

    mutating func take(_ raw: String) {
        if raw.hasPrefix("\\") { return }
        guard let first = raw.first else {
            append(.context, text: "")
            return
        }
        let text = VisibleText.show(String(raw.dropFirst()))
        switch first {
        case "+": append(.added, text: text)
        case "-": append(.removed, text: text)
        default: append(.context, text: text)
        }
    }

    private mutating func append(_ kind: DiffLine.Kind, text: String) {
        switch kind {
        case .context:
            lines.append(DiffLine(kind: kind, oldNumber: oldNumber, newNumber: newNumber, text: text))
            oldNumber += 1
            newNumber += 1
        case .added:
            lines.append(DiffLine(kind: kind, oldNumber: nil, newNumber: newNumber, text: text))
            newNumber += 1
        case .removed:
            lines.append(DiffLine(kind: kind, oldNumber: oldNumber, newNumber: nil, text: text))
            oldNumber += 1
        }
    }

    func build() -> DiffHunk {
        DiffHunk(header: header, lines: lines)
    }

    private static func parseHeader(_ line: String) -> (old: Int, new: Int)? {
        // @@ -12,4 +12,5 @@ optional
        let parts = line.split(separator: " ")
        guard parts.count >= 3 else { return nil }
        guard let old = startNumber(parts[1], sign: "-"), let new = startNumber(parts[2], sign: "+") else {
            return nil
        }
        return (old, new)
    }

    private static func startNumber(_ token: Substring, sign: Character) -> Int? {
        guard token.first == sign else { return nil }
        let body = token.dropFirst()
        let start = body.split(separator: ",").first ?? body
        return Int(start)
    }
}
