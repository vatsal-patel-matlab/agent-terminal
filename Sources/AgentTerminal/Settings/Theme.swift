import AppKit

/// Every colour and shape the app uses.
enum Theme {
    static let window = rgb(0x161618)
    static let terminal = window
    static let text = rgb(0xE6E6E8)
    static let mutedText = rgb(0xA0A0A6)
    static let codeText = rgb(0xC4C4CA)
    /// Only for the main button, with white text on it.
    static let accent = rgb(0x2F6FDB)
    static let accentHover = rgb(0x3A7AE6)
    /// The same blue, light enough for text, lines and the cursor.
    static let accentText = rgb(0x6AA9F4)
    static let selection = rgb(0x303035)
    static let field = NSColor.white.withAlphaComponent(0.05)
    static let hairline = NSColor.white.withAlphaComponent(0.09)
    static let hover = NSColor.white.withAlphaComponent(0.06)
    static let selected = NSColor.white.withAlphaComponent(0.08)
    static let selectedTab = NSColor.white.withAlphaComponent(0.12)
    static let raised = rgb(0x1E1E21)
    static let key = NSColor.white.withAlphaComponent(0.07)
    static let activityRun = rgb(0x5CBFD0)

    static let paneRadius: CGFloat = 8
    static let controlRadius: CGFloat = 6
    static let cardRadius: CGFloat = 10
    static let paneGap: CGFloat = 8

    /// Black, red, green, yellow, blue, magenta, cyan, white, then the bright versions.
    static let ansi: [UInt32] = [
        0x3A3A40, 0xF0717E, 0x8FD18A, 0xE8C27A, 0x7AA8FF, 0xC49BFF, 0x6FD0DC, 0xCACACE,
        0x77777E, 0xFF8E99, 0xA9E5A3, 0xF8D798, 0x9CC0FF, 0xD8B8FF, 0x93E4EE, 0xF4F4F6,
    ]
    static let statusWorking = rgb(0x5CBFD0)
    static let statusPermission = rgb(0xE8AE4F)
    static let statusQuestion = rgb(0xC79BE8)
    static let statusDone = rgb(0x62BE86)
    static let statusFailed = rgb(0xF0716B)

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
