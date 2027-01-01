import Foundation

extension HexColor {
    private static let white = HexColor(0xFFFFFF)
    private static let black = HexColor(0x000000)

    /// Nothing of the other colour at 0, and only the other colour at 1.
    public func mixed(with other: HexColor, _ share: Double) -> HexColor {
        func channel(_ shift: UInt32) -> UInt32 {
            let (mine, theirs) = (Double(value >> shift & 0xFF), Double(other.value >> shift & 0xFF))
            return UInt32((mine + (theirs - mine) * share.limited(to: 0 ... 1)).rounded()) << shift
        }
        return HexColor(channel(16) | channel(8) | channel(0))
    }

    /// White or black, for text on this colour.
    public var readableInk: HexColor {
        let white = contrast(with: Self.white)
        return white >= ThemePalette.readableContrast || white >= contrast(with: Self.black) ? Self.white : Self.black
    }

    /// This colour, or the nearest one that can be read on the background.
    public func readable(on background: HexColor) -> HexColor {
        let ink = background.readableInk
        let steps = stride(from: 0.0, through: 1, by: 0.1).lazy.map { self.mixed(with: ink, $0) }
        return steps.first { $0.contrast(with: background) >= ThemePalette.readableContrast } ?? ink
    }
}

/// The user picks a few colours. The ones made from them change along, so a custom theme stays readable.
extension ThemePalette {
    public mutating func setBackground(_ color: HexColor) {
        isDark = color.readableInk.value != 0
        window = color
        terminal = color
        raised = color.mixed(with: color.readableInk, 0.04)
        mutedText = mutedText.readable(on: color)
        codeText = codeText.readable(on: color)
        accentText = accent.readable(on: color)
        working = working.readable(on: color)
        permission = permission.readable(on: color)
        question = question.readable(on: color)
        done = done.readable(on: color)
        failed = failed.readable(on: color)
    }

    public mutating func setText(_ color: HexColor) {
        text = color
        mutedText = color.mixed(with: terminal, 0.3).readable(on: terminal)
        codeText = color.mixed(with: terminal, 0.15).readable(on: terminal)
    }

    public mutating func setAccent(_ color: HexColor) {
        accent = color
        // Away from its own text, so the text stays readable while the mouse is over the button.
        accentHover = color.mixed(with: color.readableInk == HexColor(0) ? HexColor(0xFFFFFF) : HexColor(0), 0.1)
        accentText = color.readable(on: terminal)
    }
}

extension AppSettings {
    /// What is behind text must not show through when the user asked the Mac for that.
    public func shownOpacity(reducesTransparency: Bool) -> Double {
        reducesTransparency ? 1 : opacity
    }

    public func isCustom(_ theme: String) -> Bool {
        customThemes.contains { $0.id == theme }
    }

    public mutating func useTheme(_ id: String, macIsDark: Bool) {
        if !followsMac {
            theme = id
        } else if macIsDark {
            darkTheme = id
        } else {
            lightTheme = id
        }
    }

    /// Copies the theme on screen and uses the copy.
    public mutating func copyTheme(newID: String, macIsDark: Bool) {
        var copy = palette(macIsDark: macIsDark)
        let names = Set(themes.map(\.name))
        let base = "\(copy.name) copy"
        copy.name = names.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !names.contains($0) } ?? base : base
        copy.id = newID
        customThemes.append(copy)
        useTheme(newID, macIsDark: macIsDark)
    }

    public mutating func editTheme(_ id: String, _ change: (inout ThemePalette) -> Void) {
        guard let index = customThemes.firstIndex(where: { $0.id == id }) else { return }
        change(&customThemes[index])
    }

    /// Wherever it was chosen, the default takes its place.
    public mutating func deleteTheme(_ id: String) {
        guard let index = customThemes.firstIndex(where: { $0.id == id }) else { return }
        let isDark = customThemes.remove(at: index).isDark
        if theme == id { theme = (isDark ? ThemePalette.dark : .light).id }
        if lightTheme == id { lightTheme = ThemePalette.light.id }
        if darkTheme == id { darkTheme = ThemePalette.dark.id }
    }

    /// An image behind a solid background would not be seen at all.
    public mutating func useBackgroundImage(_ path: String) {
        backgroundImage = path
        if opacity == Self.opacities.upperBound { opacity = Self.opacityOverImage }
    }

    public static let opacityOverImage = 0.85

    /// Keeps the shortcuts and the user's own themes.
    public mutating func resetAppearance() {
        var fresh = AppSettings()
        fresh.customThemes = customThemes
        fresh.shortcuts = shortcuts
        self = fresh
    }
}
