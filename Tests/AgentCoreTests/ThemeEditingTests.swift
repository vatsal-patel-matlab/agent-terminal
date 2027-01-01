import Testing
@testable import AgentCore

struct ThemeEditingTests {
    private let white = HexColor(0xFFFFFF)
    private let black = HexColor(0)

    @Test func everyBuiltInButtonHasWhiteText() {
        for theme in ThemePalette.builtIn { #expect(theme.accent.readableInk == white, "\(theme.name)") }
        #expect(HexColor(0xFFE680).readableInk == black)
    }

    @Test func colorsBecomeReadableAndReadableOnesStay() {
        #expect(HexColor(0xE6E6E8).readable(on: black) == HexColor(0xE6E6E8))
        for background in [white, black, HexColor(0x808080), HexColor(0xFFE680), HexColor(0x0000FF)] {
            #expect(HexColor(0x777777).readable(on: background).contrast(with: background) >= 4.5, "\(background.text)")
        }
    }

    @Test func newBackgroundTakesTheOtherColorsAlong() {
        var theme = ThemePalette.dark
        theme.setBackground(white)
        #expect(!theme.isDark)
        #expect(theme.window == white && theme.terminal == white)
        for color in [theme.mutedText, theme.codeText, theme.accentText, theme.working, theme.permission,
                      theme.question, theme.done, theme.failed] {
            #expect(color.contrast(with: white) >= 4.5)
        }
        // The user's own text colour stays as it is, and the settings warn.
        #expect(theme.text == ThemePalette.dark.text)
        #expect(!theme.isReadable)
        theme.setText(black)
        #expect(theme.isReadable)
        #expect(theme.mutedText.contrast(with: white) >= 4.5)
    }

    @Test func accentWorksForButtonsAndText() {
        for color in [HexColor(0xFFE680), HexColor(0x101010), HexColor(0x2F6FDB)] {
            var theme = ThemePalette.dark
            theme.setAccent(color)
            #expect(theme.accentHover.contrast(with: color.readableInk) >= color.contrast(with: color.readableInk))
            #expect(theme.accentText.contrast(with: theme.terminal) >= 4.5)
        }
    }

    @Test func copiesAreUsedAndHaveTheirOwnName() {
        var settings = AppSettings()
        settings.copyTheme(newID: "a", macIsDark: false)
        #expect(settings.theme == "a")
        settings.theme = "dark"
        settings.followsMac = true
        settings.copyTheme(newID: "b", macIsDark: true)
        #expect(settings.darkTheme == "b")
        #expect(settings.theme == "dark")
        #expect(settings.customThemes.map(\.name) == ["Dark copy", "Dark copy 2"])
        settings.editTheme("a") { $0.name = "Mine" }
        settings.editTheme("dark") { $0.name = "Changed" }
        #expect(settings.customThemes.map(\.name) == ["Mine", "Dark copy 2"])
        #expect(ThemePalette.dark.name == "Dark")
    }

    @Test func deletedThemesAreReplacedWhereTheyWereChosen() {
        var settings = AppSettings()
        settings.theme = "light"
        settings.copyTheme(newID: "a", macIsDark: true)
        settings.lightTheme = "a"
        settings.deleteTheme("dark")
        settings.deleteTheme("a")
        #expect(settings.customThemes.isEmpty)
        #expect(settings.theme == "light" && settings.lightTheme == "light" && settings.darkTheme == "dark")
    }

    @Test func resetKeepsShortcutsAndOwnThemes() {
        var settings = AppSettings()
        settings.copyTheme(newID: "a", macIsDark: true)
        settings.shortcuts = ["inbox": ""]
        settings.useBackgroundImage("/tmp/x.png")
        #expect(settings.opacity == AppSettings.opacityOverImage)
        settings.padding = 20
        settings.resetAppearance()
        var expected = AppSettings()
        expected.customThemes = settings.customThemes
        expected.shortcuts = ["inbox": ""]
        #expect(settings == expected)
        #expect(settings.customThemes.count == 1)
    }

    @Test func imageKeepsAChosenOpacityAndReduceTransparencyWins() {
        var settings = AppSettings()
        settings.opacity = 0.5
        settings.useBackgroundImage("/tmp/x.png")
        #expect(settings.opacity == 0.5)
        #expect(settings.shownOpacity(reducesTransparency: false) == 0.5)
        #expect(settings.shownOpacity(reducesTransparency: true) == 1)
    }

    @Test func paneTextSizeKeepsItsDifferenceAndItsLimits() {
        let (pane, other) = (PaneID(), PaneID())
        var sizes = TextSizes()
        sizes.change(pane, by: 2, general: 13)
        #expect(sizes.size(of: pane, general: 13) == 15)
        #expect(sizes.size(of: pane, general: 20) == 22)
        #expect(sizes.size(of: other, general: 20) == 20)
        for _ in 0 ..< 50 { sizes.change(pane, by: 1, general: 13) }
        #expect(sizes.size(of: pane, general: 13) == 32)
        sizes.change(pane, by: -1, general: 13)
        #expect(sizes.size(of: pane, general: 13) == 31)
        for _ in 0 ..< 50 { sizes.change(pane, by: -1, general: 13) }
        #expect(sizes.size(of: pane, general: 13) == 9)
        sizes.reset(pane)
        #expect(sizes == TextSizes())
    }
}
