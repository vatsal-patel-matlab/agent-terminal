import AgentCore
import AppKit

/// Reads the commands of the palette from the menus, so a new menu item is in the palette by itself.
@MainActor
enum MenuCommands {
    /// The palette itself, and the numbered tabs: the palette lists the tabs by name.
    private static let skipped: Set<Selector> = [
        #selector(AppMenuTarget.showPalette(_:)), #selector(AppMenuTarget.selectTab(_:)),
    ]

    /// Other words for a command. What is inside the settings window is found here too.
    private static let keywords: [Selector: [String]] = [
        #selector(AppMenuTarget.showSettings(_:)): ["Preferences", "Browser", "Let Claude use it", "Terminal Text Size", "Font", "Open my tabs again", "Resume Claude chats automatically", "Keep the Mac awake", "Theme", "Dark Mode", "Light Mode", "Cursor", "Opacity"],
        #selector(AppMenuTarget.searchChats(_:)): ["Find Old Conversation", "History"],
        #selector(AppMenuTarget.showShortcuts(_:)): ["Hotkeys", "Help", "Cheat Sheet"],
        #selector(AppMenuTarget.makeTextBigger(_:)): ["Font", "Zoom In"],
        #selector(AppMenuTarget.makeTextSmaller(_:)): ["Font", "Zoom Out"],
        #selector(AppMenuTarget.makeTextNormal(_:)): ["Font", "Reset Zoom"],
    ]

    /// Call it while the terminal has the keyboard. Copy and Find are only on for the view that has it.
    static func entries(in menu: NSMenu?, path: [String] = []) -> [PaletteEntry] {
        guard let menu else { return [] }
        menu.delegate?.menuNeedsUpdate?(menu)
        // Runs validateMenuItem, which also sets some titles.
        menu.update()
        return shownItems(of: menu).flatMap { item -> [PaletteEntry] in
            if let submenu = item.submenu {
                return entries(in: submenu, path: path + [submenu.title.isEmpty ? item.title : submenu.title])
            }
            return entry(for: item, path: path).map { [$0] } ?? []
        }
    }

    /// Without the second version that macOS adds to some items for the Option key.
    private static func shownItems(of menu: NSMenu) -> [NSMenuItem] {
        menu.items.filter { !$0.isHidden && !$0.isSeparatorItem && !$0.isAlternate }
    }

    /// Every shortcut of the menus, also of commands that cannot be used right now or have no keys yet.
    static func shortcuts(in menu: NSMenu?) -> [ShortcutItem] {
        guard let menu else { return [] }
        menu.update()
        return shownItems(of: menu).flatMap { item -> [ShortcutItem] in
            if let submenu = item.submenu { return shortcuts(in: submenu) }
            guard let action = item.action, action != #selector(AppMenuTarget.selectTab(_:)),
                  item.representedObject is AppAction || MenuShortcut.text(of: item) != nil
            else { return [] }
            return [ShortcutItem(
                title: item.title, keys: MenuShortcut.text(of: item) ?? "", look: .of(action, menu: menu.title),
                action: item.representedObject as? AppAction
            )]
        }
    }

    private static func entry(for item: NSMenuItem, path: [String]) -> PaletteEntry? {
        guard item.isEnabled, let action = item.action, !skipped.contains(action) else { return nil }
        let place = path.joined(separator: " › ")
        return PaletteEntry(
            item: PaletteItem(
                key: "\(place) › \(item.title)", title: item.title, path: place, keywords: keywords[action] ?? []
            ),
            shortcut: MenuShortcut.text(of: item), look: .of(action, menu: path.first),
            run: {
                if !NSApp.sendAction(action, to: item.target, from: item) {
                    Log.app.error("palette command not run action=\(action.description, privacy: .public) reason=nobody takes it")
                }
            }
        )
    }
}

/// Writes a shortcut the way the menus do.
enum MenuShortcut {
    private static let modifiers: [(flag: NSEvent.ModifierFlags, symbol: String)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    private static let keys: [String: String] = [
        "\r": "↩", "\t": "⇥", "\u{1B}": "⎋", "\u{8}": "⌫", "\u{7F}": "⌫", " ": "Space",
        "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→",
    ]

    @MainActor
    static func text(of item: NSMenuItem) -> String? {
        let key = item.keyEquivalent
        guard !key.isEmpty else { return nil }
        var flags = item.keyEquivalentModifierMask
        // In a menu item, a capital letter means Shift.
        if key != key.lowercased() { flags.insert(.shift) }
        let symbols = modifiers.filter { flags.contains($0.flag) }.map(\.symbol).joined()
        return symbols + (keys[key] ?? key.uppercased())
    }
}
