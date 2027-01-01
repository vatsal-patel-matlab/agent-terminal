import AgentCore
import SwiftUI

/// One line of the palette and what it does.
struct PaletteEntry {
    let item: PaletteItem
    let shortcut: String?
    let look: CommandLook
    /// The heading that it is under.
    var section = ""
    /// Only for an old chat.
    var chat: ClaudeChatMatch?
    let run: () -> Void

    var spoken: String {
        [item.title, look.detail ?? item.path, shortcut, chat?.snippet].compactMap { $0 }.joined(separator: ", ")
    }
}

enum PaletteMode: CaseIterable {
    case everything, chats

    var name: String { self == .chats ? "Chats" : "All" }
    var title: String { self == .chats ? "Search Chats" : "Command Palette" }
    var placeholder: String { self == .chats ? "Search your Claude chats" : "Search commands, tabs and chats" }
    /// With fewer letters, almost every chat would be found.
    var lettersForChats: Int { self == .chats ? 0 : 3 }
}

@MainActor
final class PaletteModel: ObservableObject {
    @Published private(set) var shown: [PaletteEntry] = []
    @Published private(set) var selected = 0

    @Published private(set) var isLoadingChats = false
    @Published var mode = PaletteMode.everything
    /// Of the page with all shortcuts.
    @Published var shortcutsKeys: String?
    /// The chats are still those of the earlier search. They stay so that the list does not flicker, and Return skips them.
    private var chatsAreOld = false

    var selectedEntry: PaletteEntry? {
        guard shown.indices.contains(selected), !(chatsAreOld && shown[selected].chat != nil) else { return nil }
        return shown[selected]
    }

    func startsSection(_ index: Int) -> Bool {
        index == 0 || shown[index].section != shown[index - 1].section
    }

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
            VStack(spacing: 10) {
                Image(systemName: model.isLoadingChats ? "hourglass" : "magnifyingglass")
                    .font(.system(size: 22))
                    .accessibilityHidden(true)
                Text(model.emptyText).font(.system(size: 13))
            }
            .foregroundStyle(Color(nsColor: Theme.mutedText))
            .opacity(model.emptyText.isEmpty ? 0 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.shown.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 0) {
                                if model.startsSection(index) {
                                    note(model.shown[index].section).accessibilityAddTraits(.isHeader)
                                }
                                PaletteRow(entry: model.shown[index], isSelected: index == model.selected, onRun: onRun)
                            }
                        }
                        if model.isLoadingChats { note(PaletteModel.loadingText) }
                    }
                    .padding(8)
                }
                .scrollIndicators(.never)
                .onChange(of: model.selected) { scroll.scrollTo($0) }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(nsColor: Theme.mutedText))
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 6)
    }
}

private struct PaletteRow: View {
    let entry: PaletteEntry
    let isSelected: Bool
    let onRun: (PaletteEntry) -> Void
    @State private var isHovered = false

    private var isChat: Bool { entry.chat != nil }
    private var background: NSColor { isSelected ? Theme.selectedTab : isHovered ? Theme.hover : .clear }

    var body: some View {
        Button {
            onRun(entry)
        } label: {
            HStack(spacing: 12) {
                CommandIcon(symbol: entry.look.symbol, isSelected: isSelected)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(entry.item.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(nsColor: Theme.text))
                            // A chat can have a long title, and its project must stay visible.
                            .layoutPriority(isChat ? 0 : 1)
                        if let detail = entry.look.detail { muted(detail).layoutPriority(isChat ? 1 : 0) }
                    }
                    if let snippet = entry.chat?.snippet, !snippet.isEmpty { muted(snippet) }
                }
                Spacer(minLength: 0)
                if let shortcut = entry.shortcut { KeycapsView(shortcut: shortcut) }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: background), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(entry.spoken)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Color(nsColor: Theme.mutedText))
    }
}

/// Everything, or only chats.
struct PaletteModePicker: View {
    @ObservedObject var model: PaletteModel
    let onPick: (PaletteMode) -> Void

    var body: some View {
        PageTabs(items: PaletteMode.allCases.map { .init(id: $0, title: $0.name) }, selected: model.mode, select: onPick)
    }
}

/// What the keys do, and the way to all shortcuts.
struct PaletteFooter: View {
    @ObservedObject var model: PaletteModel
    let onShortcuts: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            KeyHint("↑↓", "Choose")
            KeyHint("↩", "Open")
            KeyHint("⇥", model.mode == .chats ? "Everything" : "Only chats")
            KeyHint("esc", "Close")
            Spacer()
            Button(action: onShortcuts) {
                KeyHint(model.shortcutsKeys ?? "", "All shortcuts")
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
