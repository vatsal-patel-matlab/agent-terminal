import Foundation

/// Splits Claude's Markdown answer into the few blocks the app draws. Unknown Markdown stays text.
public enum ReplyBlock: Equatable, Sendable {
    case heading(String)
    case paragraph(String)
    case item(marker: String, level: Int, text: String)
    /// Code and tables, where every space counts.
    case code(String)

    private static let fence = "```"
    private static let bullet = "•"

    public static func parse(_ text: String) -> [ReplyBlock] {
        var blocks: [ReplyBlock] = []
        var code: [String]?
        var continues = false
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(fence) {
                if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
                code = code == nil ? [] : nil
                continues = false
            } else if code != nil {
                code?.append(line)
            } else if trimmed.isEmpty {
                continues = false
            } else {
                add(line, trimmed: trimmed, to: &blocks, continues: continues)
                continues = true
            }
        }
        if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) }
        return blocks
    }

    private static func add(_ line: String, trimmed: String, to blocks: inout [ReplyBlock], continues: Bool) {
        if let heading = heading(trimmed) {
            blocks.append(.heading(heading))
        } else if let item = item(line, trimmed: trimmed) {
            blocks.append(item)
        } else if trimmed.hasPrefix("|") {
            if continues, case .code(let table) = blocks.last {
                blocks[blocks.count - 1] = .code("\(table)\n\(trimmed)")
            } else {
                blocks.append(.code(trimmed))
            }
        } else if continues, case .paragraph(let start) = blocks.last {
            blocks[blocks.count - 1] = .paragraph("\(start)\n\(trimmed)")
        } else if continues, case .item(let marker, let level, let start) = blocks.last {
            blocks[blocks.count - 1] = .item(marker: marker, level: level, text: "\(start)\n\(trimmed)")
        } else {
            blocks.append(.paragraph(trimmed))
        }
    }

    private static func heading(_ line: String) -> String? {
        let text = line.drop { $0 == "#" }
        guard text.count < line.count, line.count - text.count <= 6, text.hasPrefix(" ") else { return nil }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func item(_ line: String, trimmed: String) -> ReplyBlock? {
        guard let space = trimmed.firstIndex(of: " ") else { return nil }
        let first = trimmed[..<space]
        let isNumber = first.last == "." && first.count > 1 && first.dropLast().allSatisfy(\.isNumber)
        guard isNumber || ["-", "*", "+"].contains(first) else { return nil }
        let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        return .item(
            marker: isNumber ? String(first) : bullet, level: min(3, indent / 2),
            text: trimmed[space...].trimmingCharacters(in: .whitespaces)
        )
    }
}
