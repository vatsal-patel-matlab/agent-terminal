import Foundation
import Testing
@testable import AgentCore

struct SettingsTests {
    private func decode(_ text: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(text.utf8))
    }

    @Test func missingAndWrongFieldsGetTheirDefaults() throws {
        #expect(try decode("{}") == AppSettings())
        let settings = try decode(#"{"theme": 7, "compact": 4, "cursorShape": "star", "padding": 12, "shortcuts": [1]}"#)
        var expected = AppSettings()
        expected.padding = 12
        #expect(settings == expected)
    }

    @Test func numbersStayInTheirRange() throws {
        let settings = try decode(#"{"padding": 900, "opacity": -2, "lineSpacing": 0, "sidebarWidth": 1}"#)
        #expect(settings.padding == 40)
        #expect(settings.opacity == 0.3)
        #expect(settings.lineSpacing == 1)
        #expect(settings.sidebarWidth == 160)
    }

    @Test func brokenCustomThemesAreLeftOut() throws {
        var short = ThemePalette.dark
        short.id = "short"
        short.ansi = []
        var mine = ThemePalette.dark
        mine.id = "mine"
        var settings = AppSettings()
        settings.customThemes = [short, mine, mine, .dark]
        #expect(settings.limited().customThemes == [mine])
        #expect(try decode(#"{"customThemes": [{"id": "x"}, 3], "compact": true}"#).compact)
    }

    @Test func themeFollowsTheMacAndUnknownOnesFallBack() {
        var settings = AppSettings()
        settings.theme = "gone"
        #expect(settings.palette(macIsDark: false) == .dark)
        settings.followsMac = true
        #expect(settings.palette(macIsDark: false) == .light)
        #expect(settings.palette(macIsDark: true) == .dark)
    }

    @Test func builtInThemesAreCompleteAndReadable() {
        for theme in ThemePalette.builtIn {
            #expect(theme.isUsable)
            for color in [theme.text, theme.mutedText, theme.codeText, theme.accentText, theme.working,
                          theme.permission, theme.question, theme.done, theme.failed] {
                #expect(color.contrast(with: theme.terminal) >= 4.5, "\(theme.name) \(color.text)")
            }
            #expect(HexColor(0xFFFFFF).contrast(with: theme.accent) >= 4.5, "\(theme.name) button")
        }
    }

    @Test func colorsAreReadAndWrittenAsText() {
        #expect(HexColor(text: "#0f1420")?.text == "#0F1420")
        #expect(HexColor(text: "+12345") == nil)
        #expect(HexColor(text: "#12345") == nil)
    }

    @Test func savesAndLoadsAndNeverTouchesABrokenFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SettingsFile(path: folder.appendingPathComponent("a/settings.json"))
        #expect(try file.load() == AppSettings())
        var settings = AppSettings()
        settings.shortcuts = ["agents": "cmd+shift+j"]
        try file.save(settings)
        #expect(try file.load() == settings)
        let broken = Data("{ nope".utf8)
        try broken.write(to: file.path)
        #expect(throws: SettingsFile.Problem.unreadable) { try file.load() }
        #expect(try Data(contentsOf: file.path) == broken)
        try Data(#"{"version": 2}"#.utf8).write(to: file.path)
        #expect(throws: SettingsFile.Problem.newerVersion) { try file.load() }
    }

    @Test func shortcutsAreReadFromText() {
        #expect(Shortcut(text: "CMD+Shift+A")?.symbols == "⇧⌘A")
        #expect(Shortcut(text: "cmd++")?.key == "+")
        #expect(Shortcut(text: "opt+cmd+left")?.text == "opt+cmd+left")
        for bad in ["", "cmd+", "hyper+a", "cmd+ab", "cmd+ "] { #expect(Shortcut(text: bad) == nil, "\(bad)") }
    }

    @Test func defaultShortcutsAreValidAndDoNotClash() {
        let rules = ShortcutRules(changed: [:])
        for action in AppAction.allCases {
            #expect(rules.shortcut(for: action) == action.defaultShortcut)
            if let keys = action.defaultShortcut { #expect(rules.problem(with: keys, for: action) == nil) }
        }
    }

    @Test func clashesAndForbiddenKeysAreNamed() throws {
        let rules = ShortcutRules(changed: ["inbox": "cmd+j", "agents": "", "newTab": "ctrl+c"])
        #expect(rules.shortcut(for: .inbox)?.text == "cmd+j")
        #expect(rules.shortcut(for: .agents) == nil)
        #expect(rules.shortcut(for: .newTab) == AppAction.newTab.defaultShortcut)
        #expect(rules.problem(with: try #require(Shortcut(text: "cmd+j")), for: .newTab) == .usedBy(.inbox))
        #expect(rules.problem(with: try #require(Shortcut(text: "a")), for: .newTab) == .needsCommand)
        #expect(rules.problem(with: try #require(Shortcut(text: "cmd+c")), for: .newTab) == .reserved)
        #expect(ShortcutRules(changed: ["inbox": "cmd+t"]).shortcut(for: .inbox) == nil)
    }

    @Test func givingKeysMovesThemAndRemovesThem() throws {
        let keys = try #require(Shortcut(text: "cmd+t"))
        let moved = ShortcutRules(changed: ShortcutRules(changed: [:]).giving(keys, to: .inbox))
        #expect(moved.shortcut(for: .inbox) == keys)
        #expect(moved.shortcut(for: .newTab) == nil)
        #expect(moved.isChanged(.newTab) && !moved.isChanged(.agents))
        let back = ShortcutRules(changed: moved.giving(AppAction.newTab.defaultShortcut, to: .newTab))
        #expect(back.shortcut(for: .newTab) == keys)
        #expect(back.shortcut(for: .inbox) == nil)
        #expect(back.giving(AppAction.inbox.defaultShortcut, to: .inbox).isEmpty)
        let none = ShortcutRules(changed: ShortcutRules(changed: [:]).giving(nil, to: .agents))
        #expect(none.shortcut(for: .agents) == nil)
        // An action without default keys stays clean.
        #expect(ShortcutRules(changed: [:]).giving(nil, to: .gitBar).isEmpty)
    }

    /// A clash that was written by hand must not come back when the first action gets other keys.
    @Test func givingKeysAlsoTakesThemFromAnActionThatOnlyWantedThem() throws {
        let rules = ShortcutRules(changed: ["inbox": "cmd+j", "agents": "cmd+j"])
        let keys = try #require(Shortcut(text: "cmd+j"))
        let given = ShortcutRules(changed: rules.giving(keys, to: .newTab))
        #expect(given.shortcut(for: .newTab)?.text == "cmd+j")
        #expect(given.shortcut(for: .inbox) == nil && given.shortcut(for: .agents) == nil)
    }

    @Test func labelsNameTheKeysOfNow() {
        let rules = ShortcutRules(changed: ["agents": "ctrl+cmd+j", "newTab": ""])
        #expect(rules.hint("Agents", for: .agents) == "Agents (⌃⌘J)")
        #expect(rules.buttonTitle("Agents", for: .agents) == "Agents  ⌃⌘J")
        #expect(rules.hint("New Tab", for: .newTab) == "New Tab")
        #expect(rules.buttonTitle("New Tab", for: .newTab) == "New Tab")
    }
}
