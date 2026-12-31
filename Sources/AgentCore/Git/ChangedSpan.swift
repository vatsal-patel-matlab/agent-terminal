import Foundation

/// The part of a line that is different from the line it replaces.
public enum ChangedSpan {
    /// Nil when the two lines have too little in common for a mark to help.
    public static func find(old: String, new: String) -> (old: Range<Int>, new: Range<Int>)? {
        let a = Array(old), b = Array(new)
        let shorter = min(a.count, b.count)
        var start = 0
        while start < shorter, a[start] == b[start] { start += 1 }
        var end = 0
        while end < shorter - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        let same = a[..<start].filter { !$0.isWhitespace }.count + a[(a.count - end)...].filter { !$0.isWhitespace }.count
        guard same * 3 >= shorter, start + end < max(a.count, b.count) else { return nil }
        return (start ..< a.count - end, start ..< b.count - end)
    }
}
