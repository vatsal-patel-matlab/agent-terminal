import Foundation

public enum CursorShape: String, Codable, Sendable, CaseIterable {
    case block, bar, underline
}

/// Everything the user can change. Each field has a default, so a missing or broken one is fine.
public struct AppSettings: Equatable, Sendable, Codable {
    public static let currentVersion = 1
    public static let lineSpacings = 1.0 ... 2.0
    public static let paddings = 0.0 ... 40.0
    public static let opacities = 0.3 ... 1.0
    public static let sidebarWidths = 160.0 ... 480.0

    public var version = currentVersion
    /// The id of a theme. Not used while the theme follows the Mac.
    public var theme = ThemePalette.dark.id
    public var followsMac = false
    public var lightTheme = ThemePalette.light.id
    public var darkTheme = ThemePalette.dark.id
    public var customThemes: [ThemePalette] = []
    /// Nil is the system font.
    public var fontName: String?
    public var lineSpacing = 1.15
    /// Space between a terminal and the edge of its pane.
    public var padding = 8.0
    public var cursorShape = CursorShape.block
    public var cursorBlinks = false
    /// Of the backgrounds. Text is always solid.
    public var opacity = 1.0
    public var blursBehind = true
    public var backgroundImage: String?
    public var showsSidebar = false
    public var sidebarWidth = 230.0
    public var compact = false
    public var showsMiniMap = false
    public var animates = true
    /// Action id to keys, such as `cmd+shift+a`. Empty means no keys.
    public var shortcuts: [String: String] = [:]

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case version, theme, followsMac, lightTheme, darkTheme, customThemes, fontName, lineSpacing, padding
        case cursorShape, cursorBlinks, opacity, blursBehind, backgroundImage, showsSidebar, sidebarWidth, compact
        case showsMiniMap, animates, shortcuts
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let base = AppSettings()
        version = box.lenient(.version, base.version)
        theme = box.lenient(.theme, base.theme)
        followsMac = box.lenient(.followsMac, base.followsMac)
        lightTheme = box.lenient(.lightTheme, base.lightTheme)
        darkTheme = box.lenient(.darkTheme, base.darkTheme)
        customThemes = box.lenientList(.customThemes)
        fontName = box.lenient(.fontName, base.fontName)
        lineSpacing = box.lenient(.lineSpacing, base.lineSpacing)
        padding = box.lenient(.padding, base.padding)
        cursorShape = box.lenient(.cursorShape, base.cursorShape)
        cursorBlinks = box.lenient(.cursorBlinks, base.cursorBlinks)
        opacity = box.lenient(.opacity, base.opacity)
        blursBehind = box.lenient(.blursBehind, base.blursBehind)
        backgroundImage = box.lenient(.backgroundImage, base.backgroundImage)
        showsSidebar = box.lenient(.showsSidebar, base.showsSidebar)
        sidebarWidth = box.lenient(.sidebarWidth, base.sidebarWidth)
        compact = box.lenient(.compact, base.compact)
        showsMiniMap = box.lenient(.showsMiniMap, base.showsMiniMap)
        animates = box.lenient(.animates, base.animates)
        shortcuts = box.lenient(.shortcuts, base.shortcuts)
        self = limited()
    }

    /// The same settings with every number in its safe range.
    public func limited() -> AppSettings {
        var safe = self
        safe.lineSpacing = lineSpacing.limited(to: Self.lineSpacings)
        safe.padding = padding.limited(to: Self.paddings)
        safe.opacity = opacity.limited(to: Self.opacities)
        safe.sidebarWidth = sidebarWidth.limited(to: Self.sidebarWidths)
        var ids = Set(ThemePalette.builtIn.map(\.id))
        safe.customThemes = customThemes.filter { $0.isUsable && ids.insert($0.id).inserted }
        return safe
    }

    public var themes: [ThemePalette] { ThemePalette.builtIn + customThemes }

    public func palette(macIsDark: Bool) -> ThemePalette {
        let wanted = followsMac ? (macIsDark ? darkTheme : lightTheme) : theme
        return themes.first { $0.id == wanted } ?? (followsMac && !macIsDark ? .light : .dark)
    }
}

extension Double {
    public func limited(to range: ClosedRange<Double>) -> Double {
        isFinite ? min(range.upperBound, max(range.lowerBound, self)) : range.lowerBound
    }
}
