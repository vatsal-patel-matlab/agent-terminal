import SwiftUI

/// A shortcut as small keys, one for each modifier and one for the key.
struct KeycapsView: View {
    private static let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]

    let shortcut: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(Self.keys(of: shortcut).enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color(nsColor: Theme.codeText))
                    .frame(minWidth: 12)
                    .padding(.horizontal, 4)
                    .frame(height: 20)
                    .background(Color(nsColor: Theme.key), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(nsColor: Theme.hairline)))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut)
    }

    static func keys(of shortcut: String) -> [String] {
        let modifiers = shortcut.prefix { Self.modifiers.contains($0) }
        let keys = shortcut.dropFirst(modifiers.count).split(separator: " ")
        return modifiers.map(String.init) + keys.map(String.init)
    }
}

/// The icon of a command on a small tile.
struct CommandIcon: View {
    let symbol: String
    var isSelected = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color(nsColor: isSelected ? Theme.onAccent : Theme.codeText))
            .frame(width: 26, height: 26)
            .background(
                Color(nsColor: isSelected ? Theme.accent : Theme.key), in: RoundedRectangle(cornerRadius: Theme.controlRadius)
            )
            .accessibilityHidden(true)
    }
}

/// A key and what it does.
struct KeyHint: View {
    let key: String
    let text: String

    init(_ key: String, _ text: String) {
        self.key = key
        self.text = text
    }

    var body: some View {
        HStack(spacing: 6) {
            if !key.isEmpty { KeycapsView(shortcut: key) }
            Text(text).font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText)).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
