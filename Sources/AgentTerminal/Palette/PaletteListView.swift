import AgentCore
import SwiftUI

/// One line of the palette and what it does.
struct PaletteEntry {
    let item: PaletteItem
    let shortcut: String?
    let run: () -> Void

    var spoken: String {
        [item.title, item.path, shortcut].compactMap { $0 }.joined(separator: ", ")
    }
}

@MainActor
final class PaletteModel: ObservableObject {
    @Published private(set) var shown: [PaletteEntry] = []
    @Published private(set) var selected = 0

    var selectedEntry: PaletteEntry? {
        shown.indices.contains(selected) ? shown[selected] : nil
    }

    func show(_ entries: [PaletteEntry]) {
        shown = entries
        selected = 0
    }

    func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        selected = (selected + delta + shown.count) % shown.count
    }
}

/// The found entries, under the search field.
struct PaletteListView: View {
    @ObservedObject var model: PaletteModel
    let onRun: (PaletteEntry) -> Void

    var body: some View {
        if model.shown.isEmpty {
            Text("Nothing found.")
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.shown.indices, id: \.self) { index in
                            row(model.shown[index], isSelected: index == model.selected)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: model.selected) { scroll.scrollTo($0) }
            }
        }
    }

    private func row(_ entry: PaletteEntry, isSelected: Bool) -> some View {
        Button {
            onRun(entry)
        } label: {
            HStack(spacing: 10) {
                Text(entry.item.title)
                    .foregroundStyle(Color(nsColor: Theme.text))
                    .layoutPriority(1)
                Text(entry.item.path)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: Theme.mutedText))
                Spacer(minLength: 0)
                if let shortcut = entry.shortcut {
                    Text(shortcut).foregroundStyle(Color(nsColor: Theme.mutedText))
                }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                isSelected ? Color(nsColor: Theme.selectedTab) : .clear,
                in: RoundedRectangle(cornerRadius: Theme.controlRadius)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.spoken)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
