import AgentCore
import AppKit

extension Shortcut {
    /// What a menu item needs for these keys.
    var menuKey: (key: String, modifiers: NSEvent.ModifierFlags) {
        (namedKey?.character ?? key, NSEvent.ModifierFlags(modifiers.map(\.flag)))
    }
}

extension Shortcut.Modifier {
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .control: return .control
        case .option: return .option
        case .shift: return .shift
        case .command: return .command
        }
    }
}

extension Shortcut.NamedKey {
    var character: String {
        switch self {
        case .left: return "\u{F702}"
        case .right: return "\u{F703}"
        case .up: return "\u{F700}"
        case .down: return "\u{F701}"
        case .enter: return "\r"
        case .delete: return "\u{8}"
        case .space: return " "
        case .tab: return "\t"
        case .escape: return "\u{1B}"
        }
    }
}
