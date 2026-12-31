import Foundation

/// Cuts one block out of a diff, byte for byte, so that Git can stage only that part.
public enum HunkPatch {
    private static let lineBreak = UInt8(ascii: "\n")

    /// Nil when the block on screen is not in this diff any more.
    public static func cut(_ hunk: DiffHunk, from diff: Data) -> Data? {
        let lines = diff.split(separator: lineBreak, omittingEmptySubsequences: false)
        let starts = lines.indices.filter { lines[$0].starts(with: Data("@@ ".utf8)) }
        let files = DiffParser.parse(String(decoding: diff, as: UTF8.self))
        guard files.count == 1, let first = starts.first, files[0].hunks.count == starts.count,
              let index = files[0].hunks.firstIndex(of: hunk)
        else { return nil }
        let end = index + 1 < starts.count ? starts[index + 1] : lines.count
        var patch = Data((lines[..<first] + lines[starts[index] ..< end]).joined(separator: [lineBreak]))
        if patch.last != lineBreak { patch.append(lineBreak) }
        return patch
    }
}
