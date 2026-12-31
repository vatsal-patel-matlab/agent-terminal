import Foundation

/// Turns dropped files into text for the terminal. Claude and the shell both read escaped paths.
public enum DroppedPaths {
    private static let safe = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-"
    )

    /// Nil when there is nothing to paste, or when a name could press Return or end the paste early.
    public static func text(for paths: [String]) -> String? {
        guard !paths.isEmpty, paths.allSatisfy(isSafeToPaste) else { return nil }
        return paths.map { escaped($0) + " " }.joined()
    }

    private static func isSafeToPaste(_ path: String) -> Bool {
        path.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: return false
            default: return true
            }
        }
    }

    private static func escaped(_ path: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in path.unicodeScalars {
            if scalar.isASCII, !safe.contains(scalar) {
                result.append("\\")
            }
            result.append(scalar)
        }
        return String(result)
    }
}
