import AgentCore
import AppKit
import Observation

/// Every colour and shape the app uses.
enum Theme {
    private static var shownPalette = ThemePalette.dark
    private static var shownOpacity: CGFloat = 1

    static var palette: ThemePalette {
        get { noteRead(); return shownPalette }
        set {
            guard newValue != shownPalette else { return }
            shownPalette = newValue
            noteChange()
        }
    }

    /// Of the backgrounds in the main window.
    static var opacity: CGFloat {
        get { noteRead(); return shownOpacity }
        set {
            guard newValue != shownOpacity else { return }
            shownOpacity = newValue
            noteChange()
        }
    }

    /// On macOS 13 a page that is open keeps its old colours until it is drawn again.
    static var redrawsOpenPages: Bool {
        if #available(macOS 14, *) { true } else { false }
    }

    private static func noteRead() {
        if #available(macOS 14, *) { _ = ThemeChanges.shared.count }
    }

    private static func noteChange() {
        if #available(macOS 14, *) { ThemeChanges.shared.count += 1 }
    }

    static var isSeeThrough: Bool { opacity < 1 }

    static var window: NSColor { color(palette.window) }
    static var terminal: NSColor { color(palette.terminal) }
    static var text: NSColor { color(palette.text) }
    static var mutedText: NSColor { color(palette.mutedText) }
    static var codeText: NSColor { color(palette.codeText) }
    /// Only for the main button, with `onAccent` text on it.
    static var accent: NSColor { color(palette.accent) }
    static var onAccent: NSColor { color(palette.accent.readableInk) }
    /// The palette's hover, unless the words on it would be hard to read there.
    static var accentHover: NSColor { color(hoverFill) }
    static var accentPressed: NSColor { color(hoverFill.mixed(with: awayFromInk, 0.2)) }
    private static var hoverFill: HexColor {
        let reads = palette.accent.readableInk.contrast(with: palette.accentHover) >= ThemePalette.readableContrast
        return reads ? palette.accentHover : palette.accent.mixed(with: awayFromInk, 0.12)
    }
    /// Mixing a fill with this makes the words on it clearer.
    private static var awayFromInk: HexColor { HexColor(palette.accent.readableInk.value == 0 ? 0xFFFFFF : 0) }
    /// The same hue, with enough contrast for text and lines.
    static var accentText: NSColor { color(palette.accentText) }
    static var cursor: NSColor { color(palette.cursor) }
    static var selection: NSColor { color(palette.selection) }
    static var raised: NSColor { color(palette.raised) }
    /// Light on a dark theme and dark on a light one. Used thinly, over a background.
    static var ink: NSColor { palette.isDark ? .white : .black }
    static var field: NSColor { ink.withAlphaComponent(0.05) }
    static var hairline: NSColor { ink.withAlphaComponent(0.09) }
    static var hover: NSColor { ink.withAlphaComponent(0.06) }
    static var selected: NSColor { ink.withAlphaComponent(0.08) }
    static var selectedTab: NSColor { ink.withAlphaComponent(0.12) }
    static var key: NSColor { ink.withAlphaComponent(0.07) }
    static var activityRun: NSColor { statusWorking }

    static let paneRadius: CGFloat = 8
    static let controlRadius: CGFloat = 6
    static let cardRadius: CGFloat = 10
    @MainActor static var paneGap: CGFloat { Density.current.paneGap }

    static var statusWorking: NSColor { color(palette.working) }
    static var statusPermission: NSColor { color(palette.permission) }
    static var statusQuestion: NSColor { color(palette.question) }
    static var statusDone: NSColor { color(palette.done) }
    static var statusFailed: NSColor { color(palette.failed) }

    /// For a filled area in the main window. The backdrop behind it is see-through already, so this adds only
    /// half, or areas in areas would end up solid.
    static func surface(_ color: NSColor) -> NSColor {
        isSeeThrough ? color.withAlphaComponent(opacity / 2) : color
    }

    static var appearance: NSAppearance? { NSAppearance(named: palette.isDark ? .darkAqua : .aqua) }

    /// The Mac's own look. Windows set their appearance and the app never does, so this stays true.
    @MainActor
    static var macIsDark: Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    static func color(_ hex: HexColor) -> NSColor {
        rgb(hex.value)
    }

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Observed, so each SwiftUI view that used a colour is drawn again when the theme changes.
@available(macOS 14, *)
@Observable
private final class ThemeChanges {
    static let shared = ThemeChanges()
    var count = 0
}

extension HexColor {
    init(_ color: NSColor) {
        let color = color.usingColorSpace(.sRGB) ?? .black
        func part(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        self.init(part(color.redComponent) << 16 | part(color.greenComponent) << 8 | part(color.blueComponent))
    }
}
