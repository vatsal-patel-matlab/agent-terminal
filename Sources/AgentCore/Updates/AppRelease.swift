import Foundation

public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    private let parts: [Int]

    /// Exactly three plain numbers, such as `0.1.12`. Anything else gives nil.
    public init?(_ text: String) {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { piece in piece.allSatisfy { $0.isASCII && $0.isNumber } ? Int(piece) : nil }
        guard pieces.count == 3, numbers.count == 3 else { return nil }
        parts = numbers
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (left: AppVersion, right: AppVersion) -> Bool {
        left.parts.lexicographicallyPrecedes(right.parts)
    }
}

/// One published version and what is new in it.
public struct AppRelease: Equatable, Sendable {
    public static let fileName = "AgentTerminal.zip"

    public let version: AppVersion
    public let notes: [String]

    public init(version: AppVersion, notes: [String]) {
        self.version = version
        self.notes = notes
    }

    /// GitHub's list of releases, newest first. Releases that cannot be used are left out. Nil when it is not a list.
    public static func read(_ data: Data) -> [AppRelease]? {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        return list.compactMap { release($0 as? [String: Any] ?? [:]) }.sorted { $0.version > $1.version }
    }

    private static func release(_ fields: [String: Any]) -> AppRelease? {
        guard fields["draft"] as? Bool != true, fields["prerelease"] as? Bool != true,
              let tag = fields["tag_name"] as? String, tag.hasPrefix("v"),
              let version = AppVersion(String(tag.dropFirst())),
              let files = fields["assets"] as? [Any],
              files.contains(where: { ($0 as? [String: Any])?["name"] as? String == fileName })
        else { return nil }
        let notes = (fields["body"] as? String ?? "").split(whereSeparator: \.isNewline).compactMap { line -> String? in
            guard line.hasPrefix("- ") else { return nil }
            let text = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : VisibleText.show(text)
        }
        return AppRelease(version: version, notes: notes)
    }
}

public enum UpdateRule {
    /// Everything the user does not have yet, so that skipped versions are listed too.
    public static func newer(in releases: [AppRelease], than current: AppVersion?) -> [AppRelease] {
        guard let current else { return [] }
        return releases.filter { $0.version > current }
    }

    /// Only an installed copy replaces itself. A copy in `dist/` belongs to whoever built it.
    public static func mayReplace(appPath: String, home: String) -> Bool {
        let folder = (appPath as NSString).deletingLastPathComponent
        return appPath.hasSuffix(".app") && ["/Applications", home + "/Applications"].contains(folder)
    }
}
