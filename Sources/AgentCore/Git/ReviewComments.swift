import Foundation

public struct ReviewComment: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var path: String
    public var startLine: Int
    public var endLine: Int
    public var side: Side
    public var code: String
    public var body: String

    public enum Side: Equatable, Sendable { case old, new }

    public init(
        id: UUID = UUID(), path: String, startLine: Int, endLine: Int,
        side: Side, code: String, body: String
    ) {
        self.id = id
        self.path = path
        self.startLine = startLine
        self.endLine = endLine
        self.side = side
        self.code = code
        self.body = body
    }
}

public enum ReviewComments {
    public static func message(comments: [ReviewComment], currentCode: (ReviewComment) -> String?) -> String {
        var lines = ["Review comments on your changes. Please address each one.", ""]
        for (index, comment) in comments.enumerated() {
            lines.append(heading(index: index + 1, comment: comment))
            let fence = fence(for: comment.code)
            lines.append(fence)
            lines.append(comment.code)
            lines.append(fence)
            let current = currentCode(comment)
            if current != comment.code {
                lines.append("This code has changed")
            }
            lines.append(comment.body)
            if index < comments.count - 1 {
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Lines may have moved, so this looks for the text of each line and not for its number.
    public static func isStillThere(_ code: String, in fileText: String) -> Bool {
        let lines = Set(DiffParser.textLines(fileText).map(VisibleText.show))
        return DiffParser.textLines(code).allSatisfy(lines.contains)
    }

    public static func tooLong(_ message: String) -> Bool {
        message.count > QueueText.promptLimit
    }

    private static func heading(index: Int, comment: ReviewComment) -> String {
        let side = comment.side == .old ? "old" : "new"
        let place: String
        if comment.startLine == comment.endLine {
            place = "line \(comment.startLine)"
        } else {
            place = "lines \(comment.startLine)-\(comment.endLine)"
        }
        return "\(index). \(comment.path), \(place) (\(side))"
    }

    /// Longer than any run of backticks inside the code, and at least three.
    static func fence(for code: String) -> String {
        var longest = 0
        var run = 0
        for character in code {
            if character == "`" {
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
        }
        return String(repeating: "`", count: max(3, longest + 1))
    }
}
