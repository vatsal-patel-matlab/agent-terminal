import AgentCore

struct DiffCommentDraft {
    var path: String
    var startLine: Int
    var endLine: Int
    var side: ReviewComment.Side
    var code: String

    /// Old and new lines together are about the new text, because that is what Claude can still find.
    init?(path: String, lines: [DiffLine]) {
        let new = lines.filter { $0.kind != .removed }
        side = new.isEmpty ? .old : .new
        let used = new.isEmpty ? lines : new
        let numbers = used.compactMap { new.isEmpty ? $0.oldNumber : $0.newNumber }
        guard let first = numbers.first, let last = numbers.last else { return nil }
        self.path = path
        startLine = first
        endLine = last
        code = used.map(\.text).joined(separator: "\n")
    }
}

/// Where the user is in the diff, so a reload can go back there.
struct DiffPlace {
    var path: String
    var offset: Int
}

enum DiffRow {
    case file(Int)
    case binary(Int)
    case hunk(Int, Int)
    case line(Int, Int, Int)
    case tooLarge
}

/// The rows of the diff table, and what each row stands for.
struct DiffRowList {
    let files: [DiffFile]
    let rows: [DiffRow]

    init(files: [DiffFile] = [], folded: Set<String> = [], tooLarge: Bool = false, showsEveryHunk: Bool = false, hidesHeader: Bool = false) {
        self.files = files
        if tooLarge {
            rows = files.indices.map { .file($0) } + (files.isEmpty ? [] : [.tooLarge])
        } else if hidesHeader, let file = files.first, files.count == 1 {
            // The bar above names this one file already.
            rows = Array(Self.rows(of: file, at: 0, isFolded: false, showsEveryHunk: showsEveryHunk).dropFirst())
        } else {
            rows = files.indices.flatMap { Self.rows(of: files[$0], at: $0, isFolded: folded.contains(files[$0].path), showsEveryHunk: showsEveryHunk) }
        }
    }

    private static func rows(of file: DiffFile, at index: Int, isFolded: Bool, showsEveryHunk: Bool) -> [DiffRow] {
        if file.isBinary { return [.file(index), .binary(index)] }
        if isFolded { return [.file(index)] }
        return [.file(index)] + file.hunks.enumerated().flatMap { hunkIndex, hunk -> [DiffRow] in
            // "Line 1" under the name of a file says nothing.
            let isTop = (hunk.lines.first?.newNumber ?? hunk.lines.first?.oldNumber ?? 1) <= 1
            return (isTop && !showsEveryHunk ? [] : [.hunk(index, hunkIndex)]) + hunk.lines.indices.map { .line(index, hunkIndex, $0) }
        }
    }

    subscript(row: Int) -> DiffRow? {
        rows.indices.contains(row) ? rows[row] : nil
    }

    func isFile(_ row: Int) -> Bool {
        if case .file = self[row] { return true }
        return false
    }

    func isLine(_ row: Int) -> Bool {
        if case .line = self[row] { return true }
        return false
    }

    func file(at row: Int) -> DiffFile? {
        switch self[row] {
        case .file(let index), .binary(let index), .hunk(let index, _), .line(let index, _, _): return files[index]
        case .tooLarge, nil: return nil
        }
    }

    func fileRow(_ path: String) -> Int? {
        rows.indices.first { isFile($0) && file(at: $0)?.path == path }
            ?? (files.count == 1 && files[0].path == path && !rows.isEmpty ? 0 : nil)
    }

    /// Longer blocks are rewritten and not edited, so a mark on each line would only be noise.
    private static let longestEdit = 40

    /// The line that this one replaces, or that replaces it.
    func mate(file: Int, hunk: Int, line: Int) -> DiffLine? {
        let lines = files[file].hunks[hunk].lines
        let kind = lines[line].kind
        guard kind != .context else { return nil }
        func end(_ start: Int, _ step: Int, _ wanted: DiffLine.Kind) -> Int {
            var index = start
            while lines.indices.contains(index), lines[index].kind == wanted, abs(index - start) <= Self.longestEdit { index += step }
            return index
        }
        let first = end(line, -1, kind) + 1, after = end(line, 1, kind)
        let count = after - first
        guard count <= Self.longestEdit else { return nil }
        let other: DiffLine.Kind = kind == .removed ? .added : .removed
        let mates = kind == .removed ? after ..< end(after, 1, other) : end(first - 1, -1, other) + 1 ..< first
        return mates.count == count ? lines[mates.lowerBound + line - first] : nil
    }

    func hunk(at row: Int) -> DiffHunk? {
        switch self[row] {
        case .hunk(let file, let hunk), .line(let file, let hunk, _): return files[file].hunks[hunk]
        case .file, .binary, .tooLarge, nil: return nil
        }
    }

    /// The comment goes to one file: the file of the first selected line.
    func draft(from selected: [Int]) -> DiffCommentDraft? {
        guard let first = selected.first, case .line(let fileIndex, _, _) = self[first] else { return nil }
        let lines = selected.compactMap { row -> DiffLine? in
            guard case .line(fileIndex, let hunk, let line) = self[row] else { return nil }
            return files[fileIndex].hunks[hunk].lines[line]
        }
        return DiffCommentDraft(path: files[fileIndex].path, lines: lines)
    }
}
