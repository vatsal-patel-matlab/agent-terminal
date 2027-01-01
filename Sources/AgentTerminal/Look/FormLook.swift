import AppKit
import SwiftUI

/// The top of a sheet.
struct SheetTitle: View {
    let symbol: String
    let title: String

    var body: some View {
        HStack(spacing: 10) {
            Tile(symbol: symbol, tint: Theme.accentText)
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(Theme.text))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// The box around a text field of one line.
    func inputFace(height: CGFloat = 32) -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .frame(height: height)
            .background(Color(Theme.window), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(Theme.hairline)))
    }
}

extension NSButton {
    /// A button in a slim bar: only its words, in the accent colour.
    func styleAsBarLink() {
        bezelStyle = .inline
        isBordered = false
        font = .systemFont(ofSize: 11, weight: .medium)
        contentTintColor = Theme.accentText
    }
}
