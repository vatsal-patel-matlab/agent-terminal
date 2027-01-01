import Foundation

/// A colour that is written as `#RRGGBB` in the settings file.
public struct HexColor: Equatable, Hashable, Sendable, Codable {
    public var value: UInt32

    public init(_ value: UInt32) {
        self.value = value & 0xFFFFFF
    }

    public init?(text: String) {
        let digits = text.hasPrefix("#") ? text.dropFirst() : text[...]
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
        self.init(value)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let color = HexColor(text: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a colour")
        }
        self = color
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }

    public var text: String { String(format: "#%06X", value) }

    /// From 1 (the same) to 21 (black on white). Below 4.5, text is hard to read.
    public func contrast(with other: HexColor) -> Double {
        let (high, low) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (high + 0.05) / (low + 0.05)
    }

    private var luminance: Double {
        func channel(_ shift: UInt32) -> Double {
            let part = Double(value >> shift & 0xFF) / 255
            return part <= 0.03928 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}

/// Every colour of one theme.
public struct ThemePalette: Equatable, Sendable, Codable, Identifiable {
    public static let ansiCount = 16
    public static let readableContrast = 4.5

    public var id: String
    public var name: String
    public var isDark: Bool
    public var window: HexColor
    public var terminal: HexColor
    public var raised: HexColor
    public var text: HexColor
    public var mutedText: HexColor
    public var codeText: HexColor
    /// Behind white text, for the main button.
    public var accent: HexColor
    public var accentHover: HexColor
    /// The accent for text and lines.
    public var accentText: HexColor
    public var cursor: HexColor
    public var selection: HexColor
    public var working: HexColor
    public var permission: HexColor
    public var question: HexColor
    public var done: HexColor
    public var failed: HexColor
    /// Black, red, green, yellow, blue, magenta, cyan, white, then the bright versions.
    public var ansi: [HexColor]

    public var isUsable: Bool { ansi.count == Self.ansiCount && !id.isEmpty }
    public var isReadable: Bool { text.contrast(with: terminal) >= Self.readableContrast }
}

extension ThemePalette {
    public static let dark = ThemePalette(
        id: "dark", name: "Dark", isDark: true,
        window: HexColor(0x161618), terminal: HexColor(0x161618), raised: HexColor(0x1E1E21),
        text: HexColor(0xE6E6E8), mutedText: HexColor(0xA0A0A6), codeText: HexColor(0xC4C4CA),
        accent: HexColor(0x2F6FDB), accentHover: HexColor(0x3A7AE6), accentText: HexColor(0x6AA9F4),
        cursor: HexColor(0x6AA9F4), selection: HexColor(0x303035),
        working: HexColor(0x5CBFD0), permission: HexColor(0xE8AE4F), question: HexColor(0xC79BE8),
        done: HexColor(0x62BE86), failed: HexColor(0xF0716B),
        ansi: [
            0x3A3A40, 0xF0717E, 0x8FD18A, 0xE8C27A, 0x7AA8FF, 0xC49BFF, 0x6FD0DC, 0xCACACE,
            0x77777E, 0xFF8E99, 0xA9E5A3, 0xF8D798, 0x9CC0FF, 0xD8B8FF, 0x93E4EE, 0xF4F4F6,
        ].map(HexColor.init)
    )

    public static let midnight = ThemePalette(
        id: "midnight", name: "Midnight", isDark: true,
        window: HexColor(0x0F1420), terminal: HexColor(0x0F1420), raised: HexColor(0x171E2E),
        text: HexColor(0xDCE3F0), mutedText: HexColor(0x93A0B8), codeText: HexColor(0xB9C4D9),
        accent: HexColor(0x3B65D9), accentHover: HexColor(0x4A74E6), accentText: HexColor(0x8AB0FF),
        cursor: HexColor(0x8AB0FF), selection: HexColor(0x28344D),
        working: HexColor(0x5CC6D8), permission: HexColor(0xF0B95C), question: HexColor(0xC9A2F0),
        done: HexColor(0x6CCB93), failed: HexColor(0xF57C7C),
        ansi: [
            0x33405C, 0xF57C7C, 0x8BD49C, 0xF0C674, 0x7FA9FF, 0xC9A2F0, 0x70D2E0, 0xC5CEDF,
            0x6F7D99, 0xFF9C9C, 0xA9E8B7, 0xFFDB96, 0xA3C2FF, 0xDEC0FF, 0x9AE6F0, 0xF2F5FB,
        ].map(HexColor.init)
    )

    public static let light = ThemePalette(
        id: "light", name: "Light", isDark: false,
        window: HexColor(0xF3F3F5), terminal: HexColor(0xFFFFFF), raised: HexColor(0xFFFFFF),
        text: HexColor(0x1D1D20), mutedText: HexColor(0x5F5F67), codeText: HexColor(0x3A3A41),
        accent: HexColor(0x2563C9), accentHover: HexColor(0x1D55B3), accentText: HexColor(0x1F5FC4),
        cursor: HexColor(0x1F5FC4), selection: HexColor(0xCFE0FA),
        working: HexColor(0x0B7285), permission: HexColor(0x8F5B00), question: HexColor(0x7A3EB1),
        done: HexColor(0x1E7A45), failed: HexColor(0xC0302B),
        ansi: [
            0x1D1D20, 0xC0302B, 0x1E7A45, 0x8F5B00, 0x1F5FC4, 0x7A3EB1, 0x0B7285, 0x6A6A72,
            0x5F5F67, 0xD43F39, 0x2A8C54, 0xA66B00, 0x3273DC, 0x8E4FC7, 0x12849A, 0x3A3A41,
        ].map(HexColor.init)
    )

    public static let paper = ThemePalette(
        id: "paper", name: "Paper", isDark: false,
        window: HexColor(0xEFE8D9), terminal: HexColor(0xFAF5EA), raised: HexColor(0xFAF5EA),
        text: HexColor(0x332E26), mutedText: HexColor(0x665E50), codeText: HexColor(0x4A4337),
        accent: HexColor(0x2D6A86), accentHover: HexColor(0x255A73), accentText: HexColor(0x2A6480),
        cursor: HexColor(0x2A6480), selection: HexColor(0xDDD3BC),
        working: HexColor(0x1F6F73), permission: HexColor(0x855400), question: HexColor(0x7B4491),
        done: HexColor(0x46702A), failed: HexColor(0xB03A2E),
        ansi: [
            0x332E26, 0xB03A2E, 0x46702A, 0x855400, 0x2A6480, 0x7B4491, 0x1F6F73, 0x756C5C,
            0x665E50, 0xC24A3D, 0x557F37, 0x966200, 0x3B7896, 0x8D55A3, 0x2C8085, 0x4A4337,
        ].map(HexColor.init)
    )

    public static let builtIn: [ThemePalette] = [dark, midnight, light, paper]
}
