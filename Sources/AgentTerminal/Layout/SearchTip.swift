import AgentCore
import AppKit
import SwiftUI

/// Shows once where the search is. It never takes the keyboard from the terminal.
@MainActor
final class SearchTip {
    private static let shownKey = "searchTipShown"
    /// The window and the tabs are in place by then.
    private static let delay: TimeInterval = 1.5

    private let defaults: UserDefaults
    private let popover = NSPopover()

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func showOnce(under button: NSView, shortcuts: ShortcutRules, onTry: @escaping () -> Void) {
        guard !defaults.bool(forKey: Self.shownKey) else { return }
        Task { [weak self, weak button] in
            try? await Task.sleep(for: .seconds(Self.delay))
            guard let self, let button else { return }
            show(under: button, shortcuts: shortcuts, onTry: onTry)
        }
    }

    private func show(under button: NSView, shortcuts: ShortcutRules, onTry: @escaping () -> Void) {
        // Not in front: then it waits for the next start.
        guard let window = button.window, window.isKeyWindow else { return }
        defaults.set(true, forKey: Self.shownKey)
        let view = SearchTipView(
            shortcuts: shortcuts,
            onTry: { [weak self] in
                self?.popover.close()
                onTry()
            },
            onClose: { [weak self] in self?.popover.close() }
        )
        popover.behavior = .applicationDefined
        popover.appearance = Theme.appearance
        let content = NSHostingController(rootView: view)
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        window.makeKey()
    }
}

struct SearchTipView: View {
    let shortcuts: ShortcutRules
    let onTry: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CommandIcon(symbol: "magnifyingglass", isSelected: true)
                Text("Find anything from here").font(.system(size: 14, weight: .semibold))
            }
            Text("Every command, every open tab and all your old Claude chats. Type a few letters and press Return.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: Theme.mutedText))
                .fixedSize(horizontal: false, vertical: true)
            line("Search", .palette)
            line("All keyboard shortcuts", .shortcuts)
            HStack {
                Button("Got It", action: onClose).buttonStyle(DashboardButtonStyle(kind: .quiet))
                Spacer()
                Button("Try It", action: onTry).buttonStyle(DashboardButtonStyle(kind: .accent))
            }
        }
        .foregroundStyle(Color(nsColor: Theme.text))
        .padding(16)
        .frame(width: 290)
    }

    private func line(_ title: String, _ action: AppAction) -> some View {
        HStack {
            Text(title).font(.system(size: 12))
            Spacer()
            if let keys = shortcuts.shortcut(for: action)?.symbols { KeycapsView(shortcut: keys) }
        }
    }
}
