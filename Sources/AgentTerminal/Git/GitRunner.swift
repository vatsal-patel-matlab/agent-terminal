import AgentCore
import Foundation

struct GitResult: Sendable {
    var exitCode: Int32
    var stdout: Data
    var stderr: String
    var timedOut: Bool
    var truncated: Bool

    /// What Git said. Conflicts are on the normal output, most other problems are not.
    var message: String {
        let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return VisibleText.show(text.isEmpty ? GitNUL.text(stdout) : text)
    }
}

/// Starts every Git command. Locates the binary once; keeps no repository state.
final class GitRunner: @unchecked Sendable {
    static let shared = GitRunner()

    let gitPath: String?
    let supportsMerge: Bool

    /// `-c name=value` pairs before every command.
    private let settings: [String]

    static let searchFolders = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]

    init(gitPath: String? = nil) {
        let found = gitPath ?? GitRunner.find("git")
        self.gitPath = found
        self.settings = []
        self.supportsMerge = GitRunner.versionSupportsMerge(gitPath: found)
    }

    /// The same Git, with settings that count more than the ones on disk.
    init(like other: GitRunner, settings: [String]) {
        gitPath = other.gitPath
        supportsMerge = other.supportsMerge
        self.settings = settings
    }

    func run(
        _ arguments: [String], in directory: String, reading: Bool, timeout: TimeInterval = GitLimits.defaultTimeout
    ) async -> GitResult {
        if GitSafety.isForbidden(arguments) {
            Log.git.error("refused forbidden git arguments")
            return GitResult(exitCode: 1, stdout: Data(), stderr: "refused", timedOut: false, truncated: false)
        }
        guard let gitPath else {
            return GitResult(exitCode: 127, stdout: Data(), stderr: "git not found", timedOut: false, truncated: false)
        }
        let settings = settings
        return await GitProcess.inBackground {
            GitProcess.run(
                gitPath: gitPath, arguments: arguments, directory: directory,
                reading: reading, timeout: timeout, pathFolders: Self.searchFolders, program: .git(settings: settings)
            )
        }
    }

    static func find(_ program: String) -> String? {
        for folder in searchFolders {
            let path = (folder as NSString).appendingPathComponent(program)
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    private static func versionSupportsMerge(gitPath: String?) -> Bool {
        guard let gitPath else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: data, as: UTF8.self)
        guard let version = parseVersion(text) else { return false }
        if version.major != GitLimits.minimumGitMajor {
            return version.major > GitLimits.minimumGitMajor
        }
        return version.minor >= GitLimits.minimumGitMinor
    }

    static func parseVersion(_ text: String) -> (major: Int, minor: Int)? {
        let parts = text.split(separator: " ")
        guard let token = parts.drop(while: { $0 != "version" }).dropFirst().first else { return nil }
        let numbers = token.split(separator: ".")
        guard numbers.count >= 2, let major = Int(numbers[0]), let minor = Int(numbers[1]) else { return nil }
        return (major, minor)
    }
}
