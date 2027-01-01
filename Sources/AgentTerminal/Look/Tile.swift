import SwiftUI

/// An icon on a small rounded square in its own colour.
struct Tile: View {
    let symbol: String
    var size: CGFloat = 28
    var tint: NSColor = Theme.mutedText

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(Color(tint))
            .tileFace(size: size, tint: tint)
            .accessibilityHidden(true)
    }
}

/// The status of an agent, in the same square.
struct StatusTile: View {
    let mark: DashboardMark
    var size: CGFloat = 28

    var body: some View {
        StatusMarkIcon(mark: mark, size: size * 0.5).tileFace(size: size, tint: mark.color)
    }
}

private extension View {
    func tileFace(size: CGFloat, tint: NSColor) -> some View {
        frame(width: size, height: size)
            .background(Color(tint).opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.27))
    }
}

extension View {
    /// A group of things that belong together, a little lighter than what is behind it.
    func card(border: NSColor = Theme.hairline) -> some View {
        background(Color(Theme.field), in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Color(border)))
    }
}

/// What is on a button: an icon, the words, and the shortcut dimmed behind them.
struct ButtonFace: View {
    let title: String
    var symbol: String?
    var shortcut: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .medium)) }
            Text(title)
            if let shortcut { Text(shortcut).font(.system(size: 12)).opacity(0.6).accessibilityHidden(true) }
        }
    }
}
