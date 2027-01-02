/// The keys that edit a line everywhere on a Mac, as the control characters that shells and Claude know.
/// SwiftTerm ignores ⌘⌫, moves by a word for ⌘← and ⌘→, and sends codes for ⌥← and ⌥→ that zsh does not know.
public enum LineKey {
    private static let known: [(keys: String, bytes: [UInt8])] = [
        ("cmd+delete", [0x15]), // Control-U
        ("cmd+left", [0x01]), // Control-A
        ("cmd+right", [0x05]), // Control-E
        ("opt+left", [0x1B, 0x62]), // Esc b
        ("opt+right", [0x1B, 0x66]), // Esc f
    ]

    /// What the terminal gets. Nil for every other key.
    public static func bytes(for shortcut: Shortcut) -> [UInt8]? {
        known.first { Shortcut(text: $0.keys) == shortcut }?.bytes
    }
}
