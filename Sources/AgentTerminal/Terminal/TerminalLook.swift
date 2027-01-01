import AgentCore
import AppKit
import SwiftTerm

/// Everything about one terminal that the settings can change.
struct TerminalLook: Equatable {
    var palette: ThemePalette
    var isSeeThrough: Bool
    var font: NSFont
    var lineSpacing: Double
    var cursorShape: CursorShape
    var cursorBlinks: Bool

    var cursorStyle: CursorStyle {
        switch cursorShape {
        case .block: return cursorBlinks ? .blinkBlock : .steadyBlock
        case .bar: return cursorBlinks ? .blinkBar : .steadyBar
        case .underline: return cursorBlinks ? .blinkUnderline : .steadyUnderline
        }
    }
}

enum TerminalFont {
    struct Choice: Identifiable, Equatable {
        /// The name that the settings file keeps.
        let id: String
        let family: String
    }

    /// The system font when there is no name, or when the font is not on this Mac or not fixed-width.
    static func named(_ name: String?, size: Double) -> NSFont {
        if let name, let font = NSFont(name: name, size: size), isFixedWidth(font) { return font }
        return .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    /// One for each family with fixed-width letters. Looks at every font on the Mac, so not on the main thread.
    nonisolated static func choices() async -> [Choice] {
        let fonts = CTFontCollectionCreateFromAvailableFonts(nil)
        let faces = (CTFontCollectionCreateMatchingFontDescriptors(fonts) as? [CTFontDescriptor] ?? []).compactMap(Face.init)
        return Dictionary(grouping: faces, by: \.family).values
            .compactMap { $0.min { $0.distance < $1.distance } }
            .filter { face in NSFont(name: face.name, size: CGFloat(TextSizeRule.normal)).map(isFixedWidth) == true }
            .map { Choice(id: $0.name, family: $0.family) }
            .sorted { $0.family.localizedStandardCompare($1.family) == .orderedAscending }
    }

    /// One fixed-width font file, such as the bold one of a family.
    private struct Face {
        let name: String
        let family: String
        /// From the regular face.
        let distance: Double

        init?(_ font: CTFontDescriptor) {
            guard let traits = CTFontDescriptorCopyAttribute(font, kCTFontTraitsAttribute) as? [CFString: Any],
                  let bits = traits[kCTFontSymbolicTrait] as? UInt32,
                  let name = CTFontDescriptorCopyAttribute(font, kCTFontNameAttribute) as? String,
                  let family = CTFontDescriptorCopyAttribute(font, kCTFontFamilyNameAttribute) as? String
            else { return nil }
            let style = CTFontSymbolicTraits(rawValue: bits)
            guard style.contains(.traitMonoSpace) else { return nil }
            self.name = name
            self.family = family
            distance = abs(traits[kCTFontWeightTrait] as? Double ?? 0) + (style.contains(.traitItalic) ? 1 : 0)
        }
    }

    /// Measured, because a font can say so and not be. A font without these letters, such as emoji, does not count.
    private static func isFixedWidth(_ font: NSFont) -> Bool {
        let letters = "iW0.".unicodeScalars
        guard letters.allSatisfy({ font.coveredCharacterSet.contains($0) }) else { return false }
        let widths = letters.map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
        return widths.allSatisfy { abs($0 - widths[0]) < 0.01 }
    }
}
