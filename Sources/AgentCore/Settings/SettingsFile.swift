import Foundation

/// Reads and writes `settings.json`. Tests pass a temporary folder.
public struct SettingsFile {
    public enum Problem: Error, Equatable, Sendable {
        /// The file stays as it is, and nothing may be written over it.
        case unreadable
        case newerVersion
    }

    public let path: URL

    public init(path: URL) {
        self.path = path
    }

    public static func configFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".config/agent-terminal", isDirectory: true)
    }

    public static func defaultPath() -> URL {
        configFolder().appendingPathComponent("settings.json")
    }

    public func load() throws -> AppSettings {
        guard FileManager.default.fileExists(atPath: path.path) else { return AppSettings() }
        guard let data = try? Data(contentsOf: path), let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            throw Problem.unreadable
        }
        guard settings.version <= AppSettings.currentVersion else { throw Problem.newerVersion }
        return settings
    }

    public func save(_ settings: AppSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try PrivateFile(url: path).write(encoder.encode(settings))
    }
}
