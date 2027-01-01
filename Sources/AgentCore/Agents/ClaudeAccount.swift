import Foundation

/// One Claude login of the user. Each has its own folder, and its settings file is in there.
public struct ClaudeAccount: Equatable, Sendable, Identifiable {
    public static let program = "claude"
    public static let folderVariable = "CLAUDE_CONFIG_DIR"

    /// What the user calls it, such as `claude-b`.
    public let name: String
    public let folder: String
    /// What is typed in a shell to start it.
    public let command: String

    public var id: String { folder }

    public var settingsURL: URL {
        URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("settings.json")
    }

    /// `folder` is where the files are. Links are followed, so that one folder is never two accounts.
    init(name: String, folder: String, command: String) {
        self.name = name
        self.folder = Self.realPath(folder)
        self.command = command
    }

    /// Plain `claude`, when nothing else is known.
    public static func standard(home: String) -> ClaudeAccount {
        ClaudeAccount(name: program, folder: standardFolder(home: home), command: program)
    }

    /// For a folder without a command of its own.
    public static func inFolder(_ folder: String, home: String) -> ClaudeAccount {
        guard realPath(folder) != realPath(standardFolder(home: home)) else { return standard(home: home) }
        let name = (folder as NSString).lastPathComponent
        return ClaudeAccount(
            name: name.hasPrefix(".") ? String(name.dropFirst()) : name, folder: folder, command: start(in: folder)
        )
    }

    /// `--resume` finds a conversation by its id from every folder. Claude writes its ids in small letters.
    public func resumeCommand(_ session: SavedSession) -> String {
        "\(command) --resume \(session.id.uuidString.lowercased())"
    }

    /// The folder exactly as given: Claude keeps one login for each way of writing it.
    static func start(in folder: String) -> String {
        "\(folderVariable)=\(ShellWord.quoted(folder)) \(program)"
    }

    static func standardFolder(home: String) -> String { home + "/.claude" }

    /// The same before and after the folder is made.
    static func realPath(_ path: String) -> String {
        if let real = realpath(path, nil) {
            defer { free(real) }
            return String(cString: real)
        }
        let parent = (path as NSString).deletingLastPathComponent
        guard !parent.isEmpty, parent != path else { return path }
        return (realPath(parent) as NSString).appendingPathComponent((path as NSString).lastPathComponent)
    }
}
