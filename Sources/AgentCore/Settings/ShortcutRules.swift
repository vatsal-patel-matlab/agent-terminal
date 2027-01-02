import Foundation

/// Which keys each action has, and whether the user may give it others.
public struct ShortcutRules: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        /// Without Command, the keys belong to the terminal.
        case needsCommand
        /// macOS or a fixed menu item uses these keys.
        case reserved
        case usedBy(AppAction)
    }

    private static let reserved = Set(
        (["q", "c", "v", "x", "a", "z", "shift+z", "f", "g", "shift+g", "m", "h", "opt+h", "tab", "space",
          // Help, and the next window. macOS takes the first before any menu sees it.
          "shift+/", "`",
          // Bigger Text without Shift, and the next waiting agent from any app.
          "=", "ctrl+opt+a",
          "o", "enter",
          // They edit the line in the terminal, see `LineKey`.
          "delete", "left", "right"] + (1 ... 9).map(String.init)).compactMap { keys -> Shortcut? in
            Shortcut(text: "cmd+\(keys)")
        }
    )

    private let changed: [String: String]

    public init(changed: [String: String]) {
        self.changed = changed
    }

    /// A broken or forbidden entry in the file counts as not changed. A clash goes to the first action.
    public func shortcut(for action: AppAction) -> Shortcut? {
        guard let wanted = wanted(action) else { return nil }
        let first = AppAction.allCases.first { self.wanted($0) == wanted }
        return first == action ? wanted : nil
    }

    public func problem(with shortcut: Shortcut, for action: AppAction) -> Problem? {
        if let problem = Self.fixedProblem(with: shortcut) { return problem }
        return AppAction.allCases.first { $0 != action && self.shortcut(for: $0) == shortcut }.map(Problem.usedBy)
    }

    public func isChanged(_ action: AppAction) -> Bool {
        shortcut(for: action) != action.defaultShortcut
    }

    /// The entries for the settings file when `action` gets these keys, or none. Another action that has them loses them.
    public func giving(_ shortcut: Shortcut?, to action: AppAction) -> [String: String] {
        var changed = changed
        for other in AppAction.allCases where other != action && shortcut != nil && wanted(other) == shortcut {
            changed[other.rawValue] = ""
        }
        changed[action.rawValue] = shortcut == action.defaultShortcut ? nil : shortcut?.text ?? ""
        return changed
    }

    /// For a tooltip, such as "New Tab (⌘T)". Without keys it is only the text.
    public func hint(_ text: String, for action: AppAction) -> String {
        shortcut(for: action).map { "\(text) (\($0.symbols))" } ?? text
    }

    /// For a button, such as "Agents  ⌘0".
    public func buttonTitle(_ text: String, for action: AppAction) -> String {
        shortcut(for: action).map { "\(text)  \($0.symbols)" } ?? text
    }

    private func wanted(_ action: AppAction) -> Shortcut? {
        guard let text = changed[action.rawValue] else { return action.defaultShortcut }
        if text.isEmpty { return nil }
        guard let shortcut = Shortcut(text: text), Self.fixedProblem(with: shortcut) == nil else { return action.defaultShortcut }
        return shortcut
    }

    private static func fixedProblem(with shortcut: Shortcut) -> Problem? {
        if !shortcut.modifiers.contains(.command) { return .needsCommand }
        return reserved.contains(shortcut) ? .reserved : nil
    }
}
