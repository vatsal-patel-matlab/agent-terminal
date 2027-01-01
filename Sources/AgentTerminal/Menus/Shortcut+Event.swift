import AgentCore
import AppKit

extension Shortcut {
    /// The keys of a press. Nil for keys that no menu can have, such as F5 or a key that only starts an accent.
    init?(event: NSEvent) {
        // `charactersIgnoringModifiers` keeps Shift, so it gives "+" for Shift and "=". With only Command it is the key
        // itself, and on a layout such as Russian the Latin letter that its menus use.
        let character = event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers ?? ""
        self.init(keyCode: event.keyCode, character: character, flags: event.modifierFlags)
    }

    init?(keyCode: UInt16, character: String, flags: NSEvent.ModifierFlags) {
        let named = NamedKey.allCases.first { $0.keyCode == keyCode }
        // macOS gives F1, Page Up and such a character of its own.
        let isFunctionKey = character.unicodeScalars.contains { (0xF700 ... 0xF8FF).contains($0.value) }
        guard named != nil || !isFunctionKey else { return nil }
        self.init(key: named?.rawValue ?? character, modifiers: Set(Modifier.allCases.filter { flags.contains($0.flag) }))
    }
}

private extension Shortcut.NamedKey {
    var keyCode: UInt16 {
        switch self {
        case .left: return 123
        case .right: return 124
        case .down: return 125
        case .up: return 126
        case .enter: return 36
        case .delete: return 51
        case .space: return 49
        case .tab: return 48
        case .escape: return 53
        }
    }
}
