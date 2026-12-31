import AppKit

/// Every colour and shape the app uses.
enum Theme {
    static let window = rgb(0x0B0D12)
    static let terminal = window
    static let text = rgb(0xD5DAE6)
    static let mutedText = rgb(0x7F889C)
    static let accent = rgb(0x8B9CFF)
    static let selection = rgb(0x2E3650)
    static let hairline = NSColor.white.withAlphaComponent(0.08)
    static let hover = NSColor.white.withAlphaComponent(0.06)
    static let selected = NSColor.white.withAlphaComponent(0.08)
    static let selectedTab = NSColor.white.withAlphaComponent(0.12)
    static let raised = rgb(0x12151C)
    static let activityRun = rgb(0x6FD0DC)

    static let paneRadius: CGFloat = 10
    static let controlRadius: CGFloat = 7
    static let paneGap: CGFloat = 8

    /// Black, red, green, yellow, blue, magenta, cyan, white, then the bright versions.
    static let ansi: [UInt32] = [
        0x2A3040, 0xF0717E, 0x8FD18A, 0xE8C27A, 0x7AA8FF, 0xC49BFF, 0x6FD0DC, 0xC3CAD9,
        0x5B6478, 0xFF8E99, 0xA9E5A3, 0xF8D798, 0x9CC0FF, 0xD8B8FF, 0x93E4EE, 0xF1F4FA,
    ]
    static let statusWorking = rgb(0x6FA8FF)
    static let statusPermission = rgb(0xFFB547)
    static let statusQuestion = rgb(0xC792FF)
    static let statusDone = rgb(0x4FD8A4)
    static let statusFailed = rgb(0xFF6577)

    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
