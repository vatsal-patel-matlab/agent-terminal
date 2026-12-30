/// Makes characters visible that could make a text look different from what it does.
public enum VisibleText {
    public static func show(_ text: String) -> String {
        guard hasHidden(text) else { return text }
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if isHidden(scalar) {
                result.append(contentsOf: code(scalar).unicodeScalars)
            } else {
                result.append(scalar)
            }
        }
        return String(result)
    }

    public static func hasHidden(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isHidden)
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isDefaultIgnorableCodePoint { return true }
        switch scalar.properties.generalCategory {
        case .control:
            return scalar != "\n" && scalar != "\t"
        case .spaceSeparator:
            // Looks like a space, but the shell reads it as a letter.
            return scalar != " "
        case .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned:
            return true
        default:
            return false
        }
    }

    private static func code(_ scalar: Unicode.Scalar) -> String {
        let hex = String(scalar.value, radix: 16, uppercase: true)
        return "⟨U+\(String(repeating: "0", count: max(0, 4 - hex.count)))\(hex)⟩"
    }
}
