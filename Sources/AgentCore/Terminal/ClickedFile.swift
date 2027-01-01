import Foundation
import UniformTypeIdentifiers

/// A real file behind a click in the terminal. Any program can print any path, so a click must never run something.
public struct ClickedFile: Equatable, Sendable {
    /// Without symlinks, so that what was checked is what opens.
    public let path: String
    public let line: Int?
    public let column: Int?
    /// False for everything that is not plainly text. Finder shows it instead.
    public let mayOpen: Bool

    /// Text for a person, a program for macOS.
    private static let runnable: Set<String> = [
        "command", "tool", "sh", "bash", "zsh", "csh", "ksh", "fish", "terminal", "workflow", "action", "scpt",
        "scptd", "applescript", "app", "pkg", "mpkg", "dmg", "jar", "jnlp", "mobileconfig", "webloc", "inetloc",
        "fileloc", "ftploc", "afploc", "url", "code-workspace",
    ]
    /// Source files that macOS does not know, or takes for something else: `.ts` is a video there.
    private static let moreText: Set<String> = [
        "ts", "tsx", "jsx", "mts", "cts", "cjs", "vue", "svelte", "astro", "scss", "sass", "less", "go", "rs", "kt",
        "kts", "cs", "dart", "lua", "ex", "exs", "gradle", "toml", "lock", "ini", "cfg", "conf", "env", "properties",
        "plist", "sql", "graphql", "proto", "prisma", "tf", "jsonl", "jsonc", "resolved",
    ]
    /// Only looking at these can make macOS connect to another computer.
    private static let networkFolders = ["/net/", "/Network/"]

    /// The first candidate that exists, looked for in each folder in turn. Reads the disk, so never on the main thread.
    public static func find(_ candidates: [PathInText], folders: [String], home: String) -> ClickedFile? {
        for candidate in candidates {
            for place in places(of: candidate.path, folders: folders, home: home) {
                if let file = ClickedFile(at: place, line: candidate.line, column: candidate.column) { return file }
            }
        }
        return nil
    }

    private static func places(of path: String, folders: [String], home: String) -> [String] {
        if path.hasPrefix("/") { return [path] }
        if path.hasPrefix("~/") { return [home + path.dropFirst()] }
        return folders.map { $0 + "/" + path }
    }

    private init?(at place: String, line: Int?, column: Int?) {
        let place = URL(fileURLWithPath: place).standardizedFileURL.path
        guard !Self.networkFolders.contains(where: place.hasPrefix), let real = realpath(place, nil) else { return nil }
        defer { free(real) }
        let url = URL(fileURLWithPath: String(cString: real))
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .volumeIsLocalKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true else { return nil }
        path = url.path
        self.line = line
        self.column = column
        mayOpen = values.isRegularFile == true && !Self.hasExecuteBit(url.path) && Self.isText(url.pathExtension)
    }

    /// An unknown answer counts as yes.
    private static func hasExecuteBit(_ path: String) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        guard let mode = attributes?[.posixPermissions] as? NSNumber else { return true }
        return mode.intValue & 0o111 != 0
    }

    /// Names without an extension, such as `Makefile` and `.gitignore`, only ever go to a text editor.
    private static func isText(_ pathExtension: String) -> Bool {
        let pathExtension = pathExtension.lowercased()
        guard !runnable.contains(pathExtension) else { return false }
        return pathExtension.isEmpty || moreText.contains(pathExtension)
            || UTType(filenameExtension: pathExtension)?.conforms(to: .text) == true
    }

    /// `cursor://file/…:42:7`, which Cursor and VS Code both document.
    public func editorURL(scheme: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "file"
        parts.path = ([path] + [line, line == nil ? nil : column].compactMap { $0.map(String.init) }).joined(separator: ":")
        return parts.url
    }
}
