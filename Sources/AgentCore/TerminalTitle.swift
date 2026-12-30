import Foundation

public enum TerminalTitle {
    /// Claude puts a moving symbol before its title. Our status icon already shows that.
    public static func withoutActivitySymbol(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.unicodeScalars.first, isActivitySymbol(first) else { return trimmed }
        let rest = trimmed.unicodeScalars.dropFirst()
        guard rest.first == " " else { return trimmed }
        return String(rest).trimmingCharacters(in: .whitespaces)
    }

    private static func isActivitySymbol(_ scalar: Unicode.Scalar) -> Bool {
        let brailleSpinner: ClosedRange<UInt32> = 0x2800...0x28FF
        return "◐◓◑◒✳✢✶✻✽·".unicodeScalars.contains(scalar) || brailleSpinner.contains(scalar.value)
    }
}
