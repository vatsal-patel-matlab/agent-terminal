import AgentCore
import SwiftUI

/// One line of the palette and what it does.
struct PaletteEntry {
    let item: PaletteItem
    let shortcut: String?
    /// Only for an old chat.
    var chat: ClaudeChatMatch?
    let run: () -> Void

    var spoken: String {
        [item.title, item.path, shortcut, chat?.snippet].compactMap { $0 }.joined(separator: ", ")
    }
}

@MainActor
final class PaletteModel: ObservableObject {
    @Published private(set) var shown: [PaletteEntry] = []
    @Published private(set) var selected = 0

    @Published private(set) var isLoadingChats = false
    /// The chats are still those of the earlier search. They stay so that the list does not flicker, and Return skips them.
    private var chatsAreOld = false

    var selectedEntry: PaletteEntry? {
        guard shown.indices.contains(selected), !(chatsAreOld && shown[selected].chat != nil) else { return nil }
        return shown[selected]
    }

    var firstChat: Int? { shown.firstIndex { $0.chat != nil } }

    /// For an empty list. Nothing while the answer is not known.
    var emptyText: String {
        if isLoadingChats { return Self.loadingText }
        return chatsAreOld ? "" : "Nothing found."
    }

    static let loadingText = "Looking through your chats…"

    func clear() {
        show([], chatsFollow: false)
    }

    func show(_ entries: [PaletteEntry], chatsFollow: Bool) {
        shown = entries + (chatsFollow ? shown.filter { $0.chat != nil } : [])
        chatsAreOld = chatsFollow
        if !chatsFollow { isLoadingChats = false }
        selected = 0
    }

    /// Under the commands. The same entry stays selected.
    func showChats(_ chats: [PaletteEntry], isLoading: Bool) {
        let key = selectedEntry?.item.key
        shown = shown.filter { $0.chat == nil } + chats
        chatsAreOld = false
        isLoadingChats = isLoading
        selected = key.flatMap { key in shown.firstIndex { $0.item.key == key } } ?? 0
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
            Text(model.emptyText)
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.shown.indices, id: \.self) { index in
                            if index == model.firstChat { note("Chats").accessibilityAddTraits(.isHeader) }
                            row(model.shown[index], isSelected: index == model.selected)
                        }
                        if model.isLoadingChats { note(PaletteModel.loadingText) }
                    }
                    .padding(6)
                }
                .onChange(of: model.selected) { scroll.scrollTo($0) }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(nsColor: Theme.mutedText))
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    private func row(_ entry: PaletteEntry, isSelected: Bool) -> some View {
        Button {
            onRun(entry)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Text(entry.item.title)
                        .foregroundStyle(Color(nsColor: Theme.text))
                        // A chat can have a long title, and its project must stay visible.
                        .layoutPriority(entry.chat == nil ? 1 : 0)
                    Text(entry.item.path)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: Theme.mutedText))
                        .layoutPriority(entry.chat == nil ? 0 : 1)
                    Spacer(minLength: 0)
                    if let shortcut = entry.shortcut {
                        Text(shortcut).foregroundStyle(Color(nsColor: Theme.mutedText))
                    }
                }
                if let snippet = entry.chat?.snippet, !snippet.isEmpty {
                    Text(snippet)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: Theme.mutedText))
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
