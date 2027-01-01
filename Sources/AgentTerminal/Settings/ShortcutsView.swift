import AgentCore
import SwiftUI

struct ShortcutItem {
    let title: String
    let keys: String
    let look: CommandLook

    @MainActor static let global = ShortcutItem(title: GlobalShortcut.title, keys: GlobalShortcut.keys, look: .init("bell", .agents))

    /// What is not in a menu.
    @MainActor static let others = [
        ShortcutItem(title: "Go to tab 1 to 9", keys: "⌘1–9", look: .init("number", .tabs)),
        ShortcutItem(title: "Open a file path in the terminal", keys: "⌘ click", look: .init("doc.text", .panels)),
        ShortcutItem(title: "Move a waiting prompt up or down", keys: "⌥ ↑ ↓", look: .init("arrow.up.arrow.down", .agents)),
        ShortcutItem(title: "Allow, or send the answer", keys: "⌘↩", look: .init("checkmark", .request)),
        ShortcutItem(title: "Deny", keys: "⌘⌫", look: .init("xmark", .request)),
        ShortcutItem(title: "Open the tab of the agent", keys: "⌘O", look: .init("terminal", .request)),
        ShortcutItem(title: "Select lines", keys: "⇧ ↑ ↓", look: .init("line.3.horizontal", .review)),
        ShortcutItem(title: "Comment on the selected lines", keys: "↩", look: .init("text.bubble", .review)),
        ShortcutItem(title: "Stage or unstage the block", keys: "S", look: .init("plus.forwardslash.minus", .review)),
        ShortcutItem(title: "Next file", keys: "]", look: .init("arrow.down.doc", .review)),
        ShortcutItem(title: "Previous file", keys: "[", look: .init("arrow.up.doc", .review)),
        ShortcutItem(title: "Fold or unfold a file", keys: "← →", look: .init("chevron.down", .review)),
    ]
}

/// Every shortcut in one place, read from the menus.
struct ShortcutsView: View {
    let items: [ShortcutItem]
    @State private var query = ""

    private var found: [ShortcutItem] {
        let searchable = items.map { PaletteItem(key: $0.title, title: $0.title, path: $0.look.group?.rawValue ?? "", keywords: [$0.keys]) }
        return PaletteSearch.ranked(searchable, query: query, recent: []).map { items[$0] }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchField.padding(.horizontal, 20).padding(.vertical, 16)
            if found.isEmpty {
                Text("No shortcut found.")
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(CommandGroup.allCases, id: \.self, content: section)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color(nsColor: Theme.mutedText))
            TextField("Search shortcuts", text: $query).textFieldStyle(.plain)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color(nsColor: Theme.field), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: Theme.hairline)))
    }

    @ViewBuilder
    private func section(_ group: CommandGroup) -> some View {
        let rows = found.filter { $0.look.group == group }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(group.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { index in
                        if index > 0 { Divider().padding(.leading, 48) }
                        row(rows[index])
                    }
                }
                .background(Color(nsColor: Theme.field), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: Theme.hairline)))
            }
        }
    }

    private func row(_ item: ShortcutItem) -> some View {
        HStack(spacing: 10) {
            CommandIcon(symbol: item.look.symbol)
            Text(item.title).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 12)
            KeycapsView(shortcut: item.keys)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .accessibilityElement(children: .combine)
    }
}
