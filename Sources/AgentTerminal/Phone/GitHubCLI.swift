import AgentCore
import Foundation

/// The one thing the app does with the GitHub tool: open a pull request. There is no merge here on purpose.
enum GitHubCLI {
    private static let host = "github.com"

    /// `owner/name` of an address on github.com. Any other address gives nil.
    static func repository(at address: String) -> String? {
        let short = "git@\(host):"
        var path: String
        if address.hasPrefix(short) {
            path = String(address.dropFirst(short.count))
        } else if let parts = URLComponents(string: address), let scheme = parts.scheme, ["https", "ssh"].contains(scheme),
                  parts.host?.lowercased() == host, parts.port == nil, parts.query == nil, parts.fragment == nil {
            path = String(parts.path.dropFirst())
        } else {
            return nil
        }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let names = path.split(separator: "/", omittingEmptySubsequences: false)
        guard names.count == 2, names.allSatisfy(isName) else { return nil }
        return path
    }

    /// The address of the new pull request, or of the one this branch already has.
    static func makePullRequest(
        repository: String, branch: String, target: String, title: String, text: String
    ) async -> Result<String, PhoneProblem> {
        guard let gh = GitRunner.find("gh") else {
            return .failure(PhoneProblem(text: "The branch was pushed, but the GitHub tool gh is not on this Mac."))
        }
        let arguments = [
            "pr", "create", "--repo=\(host)/\(repository)", "--head=\(branch)", "--base=\(target)", "--title=\(title)", "--body=\(text)",
        ]
        // Not in the worktree: gh runs Git by itself and would read the files that Claude can change.
        let folder = FileManager.default.homeDirectoryForCurrentUser.path
        let result = await GitProcess.inBackground {
            GitProcess.run(
                gitPath: gh, arguments: arguments, directory: folder, reading: false, timeout: GitLimits.mergeTimeout,
                pathFolders: GitRunner.searchFolders,
                program: .other(variables: ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1"])
            )
        }
        // When there is one already, gh fails and names it.
        if let url = pullRequest(in: result, repository: repository) { return .success(url) }
        Log.phone.error("pull request failed exit=\(result.exitCode, privacy: .public)")
        let reason = result.timedOut || result.message.isEmpty ? "GitHub did not answer." : result.message
        return .failure(PhoneProblem(text: "The branch was pushed, but no pull request was made. " + reason))
    }

    private static func pullRequest(in result: GitResult, repository: String) -> String? {
        let start = "https://\(host)/\(repository)/pull/"
        let words = (String(decoding: result.stdout, as: UTF8.self) + "\n" + result.stderr).split(whereSeparator: \.isWhitespace)
        return words.map(String.init).last { word in
            let number = word.dropFirst(start.count)
            return word.lowercased().hasPrefix(start.lowercased()) && !number.isEmpty && number.allSatisfy(\.isNumber)
        }
    }

    private static func isName(_ text: Substring) -> Bool {
        !text.isEmpty && !text.hasPrefix(".") && !text.hasPrefix("-")
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }
    }
}
