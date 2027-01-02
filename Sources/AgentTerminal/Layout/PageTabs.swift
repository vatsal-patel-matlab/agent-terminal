import SwiftUI

/// Switches between pages of the same thing. It never opens another place.
struct PageTabs<ID: Hashable>: View {
    struct Item: Identifiable {
        var id: ID
        var title: String
        var count = 0
    }

    let items: [Item]
    let selected: ID
    let select: (ID) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                Button { select(item.id) } label: { face(item) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.count > 0 ? "\(item.title), \(item.count)" : item.title)
                    .accessibilityAddTraits(item.id == selected ? [.isSelected] : [])
            }
        }
        .padding(2)
        .background(Color(Theme.ink).opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
        .fixedSize()
    }

    private func face(_ item: Item) -> some View {
        HStack(spacing: 6) {
            Text(item.title)
            if item.count > 0 {
                Text("\(item.count)").monospacedDigit().foregroundStyle(Color(Theme.codeText))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Color(item.id == selected ? Theme.text : Theme.codeText))
        .padding(.horizontal, 10)
        .frame(height: 22)
        .hoverFace(radius: Theme.controlRadius - 2, selected: item.id == selected ? Theme.ink.withAlphaComponent(0.11) : nil)
    }
}
