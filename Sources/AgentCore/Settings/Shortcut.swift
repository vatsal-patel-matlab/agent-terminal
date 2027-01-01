import Foundation

/// Keys for one action. Written as `cmd+shift+a` in the settings file.
public struct Shortcut: Equatable, Hashable, Sendable {
    public enum Modifier: String, CaseIterable, Sendable {
        // In the order in which macOS shows them.
        case control = "ctrl", option = "opt", shift, command = "cmd"

        var symbol: String {
            switch self {
            case .control: return "⌃"
            case .option: return "⌥"
            case .shift: return "⇧"
            case .command: return "⌘"
            }
        }
    }

    /// Keys without a character of their own.
    public enum NamedKey: String, CaseIterable, Sendable {
        case left, right, up, down, enter, delete, space, tab, escape

        var symbol: String {
            switch self {
            case .left: return "←"
            case .right: return "→"
            case .up: return "↑"
            case .down: return "↓"
            case .enter: return "↩"
            case .delete: return "⌫"
            case .space: return "Space"
            case .tab: return "⇥"
            case .escape: return "⎋"
            }
        }
    }

    /// One lowercase character, or the name of a `NamedKey`.
    public let key: String
    public let modifiers: Set<Modifier>

    public init?(key: String, modifiers: Set<Modifier>) {
        let key = key.lowercased()
        guard key.count == 1 || NamedKey(rawValue: key) != nil,
              !key.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0 == " " })
        else { return nil }
        self.key = key
        self.modifiers = modifiers
    }

    public init?(text: String) {
        // The key itself can be "+".
        let endsInPlus = text.hasSuffix("++")
        var parts = (endsInPlus ? String(text.dropLast(2)) : text).lowercased().split(separator: "+").map(String.init)
        guard let key = endsInPlus ? "+" : parts.popLast() else { return nil }
        let modifiers = parts.compactMap(Modifier.init)
        guard modifiers.count == parts.count else { return nil }
        self.init(key: key, modifiers: Set(modifiers))
    }

    public var namedKey: NamedKey? { NamedKey(rawValue: key) }

    public var text: String {
        (Modifier.allCases.filter(modifiers.contains).map(\.rawValue) + [key]).joined(separator: "+")
    }

    /// As in a Mac menu, such as ⇧⌘A.
    public var symbols: String {
        Modifier.allCases.filter(modifiers.contains).map(\.symbol).joined() + (namedKey?.symbol ?? key.uppercased())
    }
}
