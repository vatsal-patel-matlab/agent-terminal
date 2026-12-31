import Foundation

/// Splits Git `-z` output. Empty trailing pieces from a final NUL are dropped.
public enum GitNUL {
    public static func records(in data: Data) -> [String] {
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
        if records.last == "" {
            records.removeLast()
        }
        return records
    }

    public static func decode(_ slice: Data.SubSequence) -> String {
        String(decoding: slice, as: UTF8.self)
    }

    public static func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
