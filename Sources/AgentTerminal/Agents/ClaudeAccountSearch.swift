import AgentCore
import Foundation

/// Asks the user's shell and looks on the disk for Claude accounts. Only reads.
struct ClaudeAccountSearch: Sendable {
    /// A shell with many start files can need more than ten seconds on a busy Mac. Nothing on screen waits for it.
    private static let timeout: TimeInterval = 60
    private static let scriptLimit = 64 * 1024

    let home: String
    let shell: String
    var environment = ProcessInfo.processInfo.environment

    /// Starts a shell, so call it off the main thread.
    func run() -> [ClaudeAccount] {
        var report = askShell() ?? ShellReport(variables: environment)
        report.definitions += scripts(in: report)
        let accounts = ClaudeAccountFinder.accounts(in: report, folders: folders(), home: home)
        Log.settings.info("claude accounts found count=\(accounts.count, privacy: .public)")
        return accounts
    }

    /// The same kind of shell as in a tab, so that it reads the same start files.
    private func askShell() -> ShellReport? {
        guard let command = ShellReport.command(shell: shell) else { return nil }
        // A tab gets these too, and some start files ask for them.
        var variables = environment
        variables["TERM"] = ShellEnvironment.term
        variables["COLORTERM"] = ShellEnvironment.colorTerm
        let result = GitProcess.run(
            gitPath: shell, arguments: ["-l", "-i", "-c", command], directory: home, reading: false,
            timeout: Self.timeout, pathFolders: GitRunner.searchFolders, program: .other(variables: variables)
        )
        let report = ShellReport.read(String(decoding: result.stdout, as: UTF8.self))
        if report == nil {
            Log.settings.error("shell did not report exit=\(result.exitCode, privacy: .public) timedOut=\(result.timedOut, privacy: .public)")
        }
        return report
    }

    /// Commands like `claude-b` that are small scripts and not aliases.
    private func scripts(in report: ShellReport) -> [ShellReport.Definition] {
        var known = Set(report.definitions.map(\.name))
        var found: [ShellReport.Definition] = []
        for folder in (report.variables["PATH"] ?? "").split(separator: ":").map(String.init) where folder.hasPrefix("/") {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for name in names.sorted() where name.contains(ClaudeAccount.program) && known.insert(name).inserted {
                let path = (folder as NSString).appendingPathComponent(name)
                if let text = script(at: path) { found.append(ShellReport.Definition(name: name, text: text)) }
            }
        }
        return found
    }

    private func script(at path: String) -> String? {
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values?.isRegularFile == true, let size = values?.fileSize, size <= Self.scriptLimit,
              FileManager.default.isExecutableFile(atPath: path),
              let data = try? Data(contentsOf: file), data.starts(with: Data("#!".utf8))
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Claude keeps this file in every account folder but the standard one. Other tools have folders with similar names.
    private func folders() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? []
        return names.filter { $0.hasPrefix(".claude") }.map { (home as NSString).appendingPathComponent($0) }.filter {
            GitPaths.exists($0 + "/.claude.json") || ($0 == home + "/.claude" && GitPaths.exists($0))
        }
    }
}
