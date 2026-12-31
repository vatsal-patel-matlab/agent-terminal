import AgentCore
import Foundation

/// Hides `.claude/worktrees/` through `.git/info/exclude` only. Never touches committed ignore files.
enum GitIgnoreCheck {
    static let excludeLine = ".claude/worktrees/"

    static func isIgnored(in directory: String, runner: GitRunner) async -> Bool {
        let result = await runner.run(
            ["check-ignore", "-q", GitLimits.worktreeFolder + "/"], in: directory, reading: true
        )
        return result.exitCode == 0 && !result.timedOut
    }

    static func hideWorktrees(commonDir: String) -> Bool {
        let info = (commonDir as NSString).appendingPathComponent("info")
        let exclude = (info as NSString).appendingPathComponent("exclude")
        do {
            try FileManager.default.createDirectory(atPath: info, withIntermediateDirectories: true)
            let existing: String
            if FileManager.default.fileExists(atPath: exclude) {
                existing = try String(contentsOfFile: exclude, encoding: .utf8)
            } else {
                existing = ""
            }
            if existing.split(whereSeparator: \.isNewline).contains(where: { $0 == excludeLine }) {
                return true
            }
            var next = existing
            if !next.isEmpty, !next.hasSuffix("\n") {
                next += "\n"
            }
            next += excludeLine + "\n"
            try next.write(toFile: exclude, atomically: true, encoding: .utf8)
            Log.git.info("worktree folders hidden from git status")
            return true
        } catch {
            Log.git.error("could not update git exclude file")
            return false
        }
    }
}
