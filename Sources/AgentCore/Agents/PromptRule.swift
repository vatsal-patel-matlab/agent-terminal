import Foundation

/// Whether a prompt may be pasted into a pane, and the text that is safe to paste.
public enum PromptRule {
    public struct Situation: Equatable, Sendable {
        public var paneOpen: Bool
        public var status: AgentStatus
        public var hasRunningCommand: Bool
        public var bracketedPaste: Bool
        public var hasUnsentText: Bool

        public init(
            paneOpen: Bool, status: AgentStatus, hasRunningCommand: Bool, bracketedPaste: Bool, hasUnsentText: Bool
        ) {
            self.paneOpen = paneOpen
            self.status = status
            self.hasRunningCommand = hasRunningCommand
            self.bracketedPaste = bracketedPaste
            self.hasUnsentText = hasUnsentText
        }
    }

    public static func maySend(_ text: String, in situation: Situation) -> Bool {
        situation.paneOpen
            && (situation.status == .done || situation.status == .ready)
            && situation.hasRunningCommand
            && situation.bracketedPaste
            && !situation.hasUnsentText
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Control characters other than new line and tab would end a bracketed paste early.
    public static func cleaned(_ text: String) -> String {
        String(text.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || scalar.properties.generalCategory != .control
        })
    }

    public static func reason(_ text: String, in situation: Situation) -> String? {
        if !situation.paneOpen { return "That tab is closed." }
        if situation.status != .done && situation.status != .ready { return "Claude is not ready for a prompt." }
        if !situation.hasRunningCommand { return "Claude is not running in that tab." }
        if !situation.bracketedPaste { return "Claude is not ready for a prompt." }
        if situation.hasUnsentText { return "You have unsent text in this tab." }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "The prompt is empty." }
        return nil
    }
}
