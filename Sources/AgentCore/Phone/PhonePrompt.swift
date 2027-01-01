import Foundation

/// Which texts the phone may send to Claude.
public enum PhonePrompt {
    private static let maxCharacters = 20_000

    /// Nil when the text may go to Claude.
    public static func problem(_ text: String) -> String? {
        let text = PromptRule.cleaned(text)
        if text.count > maxCharacters { return "The prompt is too long." }
        let first = text.unicodeScalars.first { scalar in
            !scalar.properties.isWhitespace && !VisibleText.hasHidden(String(scalar))
        }
        guard let first else { return "The prompt is empty." }
        // `!` runs a shell command outside the sandbox. The wide forms from some keyboards count too.
        if ["!", "/"].contains(String(first).precomposedStringWithCompatibilityMapping) {
            return "A prompt from the phone cannot start with ! or /."
        }
        return nil
    }
}
