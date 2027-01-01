import Foundation
import Testing
@testable import AgentCore

private let home = "/Users/me"

private func report(_ aliases: String = "", functions: String = "", variables: String = "") -> ShellReport? {
    ShellReport.read("""
    hello
    --agent-terminal-variables
    HOME=\(home)
    \(variables)
    --agent-terminal-aliases
    \(aliases)
    --agent-terminal-functions
    \(functions)
    --agent-terminal-end
    """)
}

private func accounts(_ report: ShellReport?, folders: [String] = []) throws -> [ClaudeAccount] {
    ClaudeAccountFinder.accounts(in: try #require(report), folders: folders, home: home)
}

@Test(arguments: [
    (#"claude-b='CLAUDE_CONFIG_DIR=~/.claude-b claude'"#, "/Users/me/.claude-b"),
    (#"alias claude-b='CLAUDE_CONFIG_DIR="$HOME/.claude-b" claude --model opus'"#, "/Users/me/.claude-b"),
    (#"claude-b='CLAUDE_CONFIG_DIR='\''/x/a b'\'' claude'"#, "/x/a b"),
    (#"claude-b='env CLAUDE_CONFIG_DIR=${HOME}/.b /opt/bin/claude'"#, "/Users/me/.b"),
    (#"claude-b='CLAUDE_CONFIG_DIR=$WORK/c claude'"#, "/work/c"),
])
func anAliasNamesItsAccount(line: String, folder: String) throws {
    let found = try accounts(report(line, variables: "WORK=/work"))
    #expect(found.map(\.name) == ["claude", "claude-b"])
    #expect(found.last?.folder == folder && found.last?.command == "claude-b")
}

@Test(arguments: [
    "ll='ls -l'", "claude-yolo='claude --model opus'",
    // Only the shell knows the folder, or it is not a full path.
    "claude-b='CLAUDE_CONFIG_DIR=$(pick) claude'", "claude-b='CLAUDE_CONFIG_DIR=$1 claude'",
    "claude-b='CLAUDE_CONFIG_DIR=$UNKNOWN/b claude'", "claude-b='CLAUDE_CONFIG_DIR=b claude'",
    // Claude is not started, even when the folder has its name.
    "use-b='export CLAUDE_CONFIG_DIR=~/.b'", "use-b='export CLAUDE_CONFIG_DIR=\"$HOME/.config/claude\"'",
    "claude-b='CLAUDE_CONFIG_DIR=\"~/.b claude'", "bad;name='CLAUDE_CONFIG_DIR=~/.b claude'", "=", "claude-b=",
])
func otherAliasesAreNoAccounts(line: String) throws {
    #expect(try accounts(report(line)).map(\.name) == ["claude"])
}

@Test func functionsOfEveryShell() throws {
    let found = try accounts(report(functions: """
    claude-zsh () {
    \tCLAUDE_CONFIG_DIR="$HOME/.z" command claude "$@"
    }
    claude-bash ()\u{20}
    {\u{20}
        export CLAUDE_CONFIG_DIR=$HOME/.b;
        claude "$@"
    }
    # Defined in /x/config.fish @ line 3
    function claude-fish --wraps=claude --description 'x'
        set -lx CLAUDE_CONFIG_DIR ~/.f
        claude $argv
    end
    claude-pick () {
    \tcase $1 in
    \t\t(a) CLAUDE_CONFIG_DIR=/a claude ;;
    \t\t(b) CLAUDE_CONFIG_DIR=/b claude ;;
    \tesac
    }
    """))
    #expect(found.map(\.name) == ["claude", "claude-bash", "claude-fish", "claude-zsh"])
    #expect(found.map(\.folder) == ["/Users/me/.claude", "/Users/me/.b", "/Users/me/.f", "/Users/me/.z"])
}

@Test func aFunctionThatDropsArgumentsIsNotTyped() throws {
    let found = try accounts(report(functions: "claude-b () {\n\tCLAUDE_CONFIG_DIR=\"/x/it's\" claude\n}"))
    #expect(found.last?.name == "claude-b")
    #expect(found.last?.command == #"CLAUDE_CONFIG_DIR='/x/it'\''s' claude"#)
}

@Test func oneFolderIsOneAccount() throws {
    let found = try accounts(
        report("cb='CLAUDE_CONFIG_DIR=~/.claude-b claude --dangerously-skip-permissions'\nclaude-b='CLAUDE_CONFIG_DIR=~/.claude-b/ claude'"),
        folders: ["/Users/me/.claude", "/Users/me/.claude-b", "/Users/me/.claude-c"]
    )
    #expect(found.map(\.name) == ["claude", "claude-b", "claude-c"])
    #expect(found.last?.command == "CLAUDE_CONFIG_DIR='/Users/me/.claude-c' claude")
}

@Test(arguments: ["claude='CLAUDE_CONFIG_DIR=/work claude'", ""])
func plainClaudeCanHaveAnotherFolder(alias: String) throws {
    let found = try accounts(
        report(alias, variables: alias.isEmpty ? "CLAUDE_CONFIG_DIR=/work" : ""), folders: ["/Users/me/.claude"]
    )
    #expect(found.map(\.folder) == ["/work", "/Users/me/.claude"])
    #expect(found.map(\.command) == ["claude", "env -u CLAUDE_CONFIG_DIR claude"])
}

@Test func aReportThatStopsEarlyIsNoReport() {
    #expect(ShellReport.read("") == nil)
    #expect(ShellReport.read("--agent-terminal-variables\nHOME=/x\n--agent-terminal-aliases\n") == nil)
    #expect(ShellReport.command(shell: "/bin/tcsh") == nil)
    #expect(ShellReport.command(shell: "/opt/homebrew/bin/fish") != nil)
}
