import Foundation

/// Checks a new prompt, compares a sent prompt with the hook, and finds a question at the end.
public enum QueueText {
    public static let promptLimit = 20_000
    public static let queueLimit = 50

    public enum Problem: Equatable, Sendable {
        case empty
        case tooLong
        case shell
        case slash
        case full
    }

    public static func problem(adding text: String, count: Int) -> Problem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        if text.count > promptLimit { return .tooLong }
        if trimmed.hasPrefix("!") { return .shell }
        if trimmed.hasPrefix("/") { return .slash }
        if count >= queueLimit { return .full }
        return nil
    }

    public static func message(for problem: Problem) -> String {
        switch problem {
        case .empty: return "The prompt is empty."
        case .tooLong: return "A prompt can have at most 20,000 characters."
        case .shell: return "Prompts that start with ! are not queued."
        case .slash: return "Prompts that start with / are not queued."
        case .full: return "This queue already has 50 prompts."
        }
    }

    /// Spaces, line ends and Claude's paste wrappers do not count as a difference.
    public static func matches(_ sent: String, eventPrompt: String?) -> Bool {
        guard let eventPrompt else { return false }
        return normalize(sent) == normalize(eventPrompt)
    }

    public static func endsWithQuestion(_ message: String?) -> Bool {
        guard let message else { return false }
        return message.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    public static func withoutPasteMarks(_ text: String) -> String {
        text.replacingOccurrences(of: "</?pasted_content[^>]*>", with: "", options: .regularExpression)
    }

    public static func normalize(_ text: String) -> String {
        withoutPasteMarks(text).split { $0.isWhitespace || $0.isNewline }.joined(separator: " ")
    }
}
