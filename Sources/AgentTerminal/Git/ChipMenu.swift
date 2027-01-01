import SwiftUI

/// A small choice that reads as a value, not as a form row.
struct ChipMenu<Items: View>: View {
    let label: String
    let value: String
    let symbol: String
    @ViewBuilder let items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Color(Theme.mutedText))
                Text(value).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 13))
            .foregroundStyle(Color(Theme.text))
            .modifier(ChipFace())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel("\(label): \(value)")
        .help(label)
    }
}

struct ChipFace: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(Color(Theme.ink).opacity(hovering ? 0.12 : 0.07))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
