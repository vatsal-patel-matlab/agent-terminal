import Foundation

/// A file that only the user can read. It is written completely and then swapped in, so a crash leaves the old one.
public struct PrivateFile: Sendable {
    public enum Problem: Error { case tooLarge, unknownVersion }

    /// Nothing this app writes here comes near this size.
    private static let maxBytes = 4 * 1024 * 1024
    private static let fileMode = 0o600
    private static let folderMode = 0o700

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Where the app keeps its own files.
    public static func inSupportFolder(_ name: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgentTerminal", isDirectory: true).appendingPathComponent(name)
    }

    public func write(_ data: Data) throws {
        let files = FileManager.default
        let folder = url.deletingLastPathComponent()
        if !files.fileExists(atPath: folder.path) {
            try files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: Self.folderMode]
            )
        }
        // A settings file is often a link into a folder of dotfiles. The link stays.
        let target = url.resolvingSymlinksInPath()
        let temp = target.deletingLastPathComponent().appendingPathComponent("\(target.lastPathComponent).writing")
        if files.fileExists(atPath: temp.path) {
            try files.removeItem(at: temp)
        }
        try data.write(to: temp, options: [])
        try files.setAttributes([.posixPermissions: Self.fileMode], ofItemAtPath: temp.path)
        if files.fileExists(atPath: target.path) {
            _ = try files.replaceItemAt(target, withItemAt: temp)
        } else {
            try files.moveItem(at: temp, to: target)
        }
        try files.setAttributes([.posixPermissions: Self.fileMode], ofItemAtPath: target.path)
    }

    private struct Versioned<Content: Codable>: Codable {
        static var current: Int { 1 }
        var version: Int
        var content: Content
    }

    public func save<Content: Codable>(_ content: Content) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try write(encoder.encode(Versioned(version: Versioned<Content>.current, content: content)))
    }

    /// Nil when there is no file yet. Throws when the file cannot be used.
    public func load<Content: Codable>(_ type: Content.Type) throws -> Content? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        guard data.count <= Self.maxBytes else { throw Problem.tooLarge }
        let found = try JSONDecoder().decode(Versioned<Content>.self, from: data)
        guard found.version == Versioned<Content>.current else { throw Problem.unknownVersion }
        return found.content
    }
}
