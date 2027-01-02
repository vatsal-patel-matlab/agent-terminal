import AgentCore
import SwiftUI

struct ShortcutItem {
    let title: String
    let keys: String
    let look: CommandLook
    /// Nil when its keys are fixed.
    var action: AppAction?

    @MainActor static let global = ShortcutItem(title: GlobalShortcut.title, keys: GlobalShortcut.keys, look: .init("bell", .agents))

    /// What is not in a menu.
    @MainActor static let others = [
        ShortcutItem(title: "Go to tab 1 to 9", keys: "⌘1–9", look: .init("number", .tabs)),
        ShortcutItem(title: "Open a file path in the terminal", keys: "⌘ click", look: .init("doc.text", .panels)),
        ShortcutItem(title: "Delete the line in the terminal", keys: "⌘⌫", look: .init("delete.left", .panels)),
        ShortcutItem(title: "Go to the start or end of the line", keys: "⌘ ← →", look: .init("arrow.left.and.right", .panels)),
        ShortcutItem(title: "Go back or forward a word", keys: "⌥ ← →", look: .init("arrow.left.and.right", .panels)),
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

/// Every shortcut in one place, read from the menus. Click the keys of a command, then press new ones.
struct ShortcutsView: View {
    let items: [ShortcutItem]
    @ObservedObject var settings: SettingsStore
    @StateObject private var recorder: ShortcutRecorder
    @State private var query = ""
    @State private var asksResetAll = false

    init(items: [ShortcutItem], settings: SettingsStore) {
        self.items = items
        self.settings = settings
        _recorder = StateObject(wrappedValue: ShortcutRecorder(settings: settings))
    }

    /// The menu is only read when the page opens, and the keys can change here.
    private func keys(of item: ShortcutItem) -> String {
        item.action.map { settings.shortcuts.shortcut(for: $0)?.symbols ?? "" } ?? item.keys
    }

    private var found: [ShortcutItem] {
        let searchable = items.map { PaletteItem(key: $0.title, title: $0.title, path: $0.look.group?.rawValue ?? "", keywords: [keys(of: $0)]) }
        return PaletteSearch.ranked(searchable, query: query, recent: []).map { items[$0] }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                searchField
                Button("Reset All…") { asksResetAll = true }
                    .buttonStyle(DashboardButtonStyle(kind: .filled))
                    .disabled(settings.settings.shortcuts.isEmpty)
            }
            .padding(.horizontal, 20).padding(.top, 16)
            Text("Click the keys of a command, then press new ones. Esc cancels and ⌫ removes them.")
                .font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.mutedText))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 10)
            if found.isEmpty {
                EmptyPage(symbol: "magnifyingglass", title: "No shortcut found")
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
        .onDisappear { recorder.stop() }
        .onChange(of: query) { _ in recorder.stop() }
        .alert("Reset all shortcuts?", isPresented: $asksResetAll) {
            Button("Reset All", role: .destructive, action: recorder.resetAll)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every command gets its original keys again.")
        }
        .alert("Move these keys?", isPresented: showsClash, presenting: recorder.clash) { clash in
            Button("Move") { recorder.settle(clash) }
            Button("Cancel", role: .cancel) {}
        } message: { clash in
            Text("\(clash.shortcut.symbols) belongs to \"\(clash.owner.title)\". If \"\(clash.action.title)\" gets it, \"\(clash.owner.title)\" has no keys.")
        }
    }

    private var showsClash: Binding<Bool> {
        Binding(get: { recorder.clash != nil }, set: { if !$0 { recorder.clash = nil } })
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color(nsColor: Theme.mutedText))
            TextField("Search shortcuts", text: $query).textFieldStyle(.plain)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color(nsColor: Theme.field), in: RoundedRectangle(cornerRadius: Theme.paneRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.paneRadius).strokeBorder(Color(nsColor: Theme.hairline)))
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
                .card()
            }
        }
    }

    private func row(_ item: ShortcutItem) -> some View {
        HStack(spacing: 10) {
            CommandIcon(symbol: item.look.symbol)
            Text(item.title).font(.system(size: 13)).lineLimit(1)
            Spacer(minLength: 12)
            if let action = item.action {
                ShortcutKeysButton(action: action, keys: keys(of: item), settings: settings, recorder: recorder)
            } else {
                // The same inset as the keys that can be clicked.
                KeycapsView(shortcut: item.keys).padding(.horizontal, 6)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .accessibilityElement(children: item.action == nil ? .combine : .contain)
    }
}

/// The keys of one command, to change them.
private struct ShortcutKeysButton: View {
    let action: AppAction
    let keys: String
    let settings: SettingsStore
    @ObservedObject var recorder: ShortcutRecorder

    private var isRecording: Bool { recorder.action == action }

    var body: some View {
        if isRecording, let refusal = recorder.refusal {
            Label(refusal, systemImage: "exclamationmark.triangle")
                .font(.system(size: 11)).foregroundStyle(Color(nsColor: Theme.statusPermission))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        if settings.shortcuts.isChanged(action) {
            RowButton(
                symbol: "arrow.uturn.backward",
                label: "Reset the shortcut of \(action.title) to \(action.defaultShortcut?.symbols ?? "no keys")"
            ) { recorder.reset(action) }
        }
        Button { isRecording ? recorder.stop() : recorder.start(action) } label: {
            Group {
                if isRecording || keys.isEmpty {
                    Text(isRecording ? "Press keys…" : "Add keys")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: isRecording ? Theme.accentText : Theme.mutedText))
                } else {
                    KeycapsView(shortcut: keys)
                }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 28)
            .hoverFace(selected: isRecording ? Theme.selectedTab : nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Press the new keys" : "Shortcut of \(action.title): \(keys.isEmpty ? "none" : keys)")
    }
}
