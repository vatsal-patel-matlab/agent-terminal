import AgentCore
import Foundation
import Testing
@testable import AgentTerminal

/// A home folder of its own, with its own shell start files and settings.
@MainActor
final class PracticeHome {
    let path: String
    let accounts: ClaudeAccounts
    nonisolated(unsafe) let defaults: UserDefaults
    private let suite = "test-" + UUID().uuidString

    init(shell: String = "/bin/zsh") throws {
        // The real path, because accounts follow links and the temporary folder is behind one.
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("agent-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        path = try #require(folder.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        defaults = try #require(UserDefaults(suiteName: suite))
        accounts = ClaudeAccounts(search: Self.search(path, shell), defaults: defaults)
    }

    deinit {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: path)
    }

    /// A workspace that touches nothing of the user.
    static func workspace(store: AgentStore? = nil, settings: SettingsStore? = nil) throws -> WorkspaceController {
        let home = try PracticeHome()
        return WorkspaceController(
            store: store ?? AgentStore(), socketPath: nil, accounts: home.accounts, browserSettings: home.browserSettings, settings: settings
        )
    }

    @MainActor var browserSettings: BrowserSettings { BrowserSettings(defaults: defaults) }

    /// The same user after the app was opened again.
    func reopened() -> ClaudeAccounts { ClaudeAccounts(search: Self.search(path, "/bin/zsh"), defaults: defaults) }

    func write(_ name: String, _ text: String, mode: Int = 0o644) throws {
        let file = URL(fileURLWithPath: path).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }

    private static func search(_ home: String, _ shell: String) -> ClaudeAccountSearch {
        ClaudeAccountSearch(home: home, shell: shell, environment: ["HOME": home, "PATH": "/usr/bin:/bin"])
    }
}

private let startFile = """
echo "Welcome back"
export PATH="$HOME/bin:$PATH"
alias claude-b='CLAUDE_CONFIG_DIR=~/.claude-b claude'
claude-cso() { CLAUDE_CONFIG_DIR="$HOME/.claude-cso" command claude "$@"; }
"""

@MainActor
@Test(arguments: [("/bin/zsh", ".zshrc"), ("/bin/bash", ".bash_profile")])
func theShellNamesEveryAccount(shell: String, file: String) async throws {
    let home = try PracticeHome(shell: shell)
    try home.write(file, startFile)
    try home.write("bin/claude-script", "#!/bin/sh\nCLAUDE_CONFIG_DIR=\"$HOME/.claude-s\" exec claude \"$@\"\n", mode: 0o755)
    try home.write(".claude-old/.claude.json", "{}")
    // Another tool's folder.
    try home.write(".claude-mem/settings.json", "{}")
    await home.accounts.refresh()
    #expect(home.accounts.all.map(\.name) == ["claude", "claude-b", "claude-cso", "claude-old", "claude-script"])
    #expect(home.accounts.all.map(\.folder) == ["", "-b", "-cso", "-old", "-s"].map { "\(home.path)/.claude\($0)" })
    #expect(home.accounts.all[3].command == "CLAUDE_CONFIG_DIR='\(home.path)/.claude-old' claude")

    // One more account later, without any setting in the app.
    try home.write(file, startFile + "\nalias claude-new='CLAUDE_CONFIG_DIR=~/.claude-new claude'\n")
    await home.accounts.refresh()
    #expect(home.accounts.all.map(\.name).contains("claude-new"))
}

@MainActor
@Test(arguments: ["/bin/zsh", "/bin/tcsh", "/nothing/here"])
func withoutAnAnswerFromTheShellTheFoldersCount(shell: String) async throws {
    let home = try PracticeHome(shell: shell)
    try home.write(".zshrc", "exit 3\n")
    try home.write(".claude-b/.claude.json", "{}")
    await home.accounts.refresh()
    #expect(home.accounts.all.map(\.name) == ["claude", "claude-b"])
}

@MainActor
@Test func theLastChoiceIsRemembered() async throws {
    let home = try PracticeHome()
    try home.write(".zshrc", startFile)
    try home.write(".claude-b/.claude.json", "{}")
    #expect(home.accounts.chosen.name == "claude")
    await home.accounts.refresh()
    home.accounts.choose(try #require(home.accounts.all.first { $0.name == "claude-b" }))

    let later = home.reopened()
    // Even before the shell has answered, it is the same account.
    #expect(later.chosen.folder == home.path + "/.claude-b")
    await later.refresh()
    #expect(later.chosen.command == "claude-b")

    try FileManager.default.removeItem(atPath: home.path + "/.claude-b")
    try home.write(".zshrc", "")
    await later.refresh()
    #expect(later.chosen.name == "claude")
}

@MainActor
@Test func everyAccountHasItsOwnConnection() async throws {
    let home = try PracticeHome()
    try home.write(".zshrc", startFile)
    try home.write(".claude/settings.json", "{}")
    try home.write(".claude-b/settings.json", "{\"model\":\"opus\"}")
    await home.accounts.refresh()
    let second = try #require(home.accounts.all.first { $0.name == "claude-b" })
    let file = ClaudeSettingsFile(fileURL: second.settingsURL, now: Date())
    try file.apply(file.prepare(connecting: true))
    await home.accounts.readStates()
    #expect(home.accounts.all.map(home.accounts.isConnected) == [false, true, false])
    #expect(try String(contentsOfFile: home.path + "/.claude/settings.json", encoding: .utf8) == "{}")
}

@MainActor
@Test func aTaskStartsInItsOwnAccount() async throws {
    let page = try await PracticePage()
    try page.home.write(".zshrc", startFile)
    await page.home.accounts.refresh()
    func command(_ folder: String?, _ usesWorktree: Bool) -> String {
        page.workspace.startPlace(of: AgentTask(
            text: "x", projectFolder: page.repo.main, usesWorktree: usesWorktree, name: "one", claudeFolder: folder
        )).command
    }
    let second = page.home.path + "/.claude-b"
    #expect(command(second, false) == "claude-b")
    #expect(command(second, true).hasPrefix("claude-b --worktree one --settings "))
    // A task from before this choice.
    #expect(command(nil, false) == "claude")
}
