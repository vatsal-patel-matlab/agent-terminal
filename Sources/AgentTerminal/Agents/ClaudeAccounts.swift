import AgentCore
import Foundation

/// The user's Claude accounts, which of them are connected, and the one they chose last.
@MainActor
final class ClaudeAccounts: ObservableObject {
    private static let chosenKey = "claudeAccount"
    /// Starting a shell is a lot of work for every look at a menu.
    private static let searchGap: TimeInterval = 60

    /// Plain `claude` first. Never empty.
    @Published private(set) var all: [ClaudeAccount]
    @Published private(set) var states: [ClaudeAccount.ID: ClaudeHooks.State] = [:]
    @Published private var chosenFolder: String?
    private let search: ClaudeAccountSearch
    private let defaults: UserDefaults
    private var running: Task<Void, Never>?
    private var searchedAt: Date?

    /// Looks for nothing until `refresh`.
    init(search: ClaudeAccountSearch, defaults: UserDefaults) {
        self.search = search
        self.defaults = defaults
        all = [.standard(home: search.home)]
        chosenFolder = defaults.string(forKey: Self.chosenKey)
    }

    /// What the user chose last.
    var chosen: ClaudeAccount { account(in: chosenFolder) }

    func choose(_ account: ClaudeAccount) {
        chosenFolder = account.folder
        defaults.set(account.folder, forKey: Self.chosenKey)
    }

    /// A folder that no command names still opens its own account, and never another one.
    func account(in folder: String?) -> ClaudeAccount {
        guard let folder else { return all[0] }
        let own = ClaudeAccount.inFolder(folder, home: search.home)
        if let known = all.first(where: { $0.id == own.id }) { return known }
        return GitPaths.exists(folder) ? own : all[0]
    }

    func isConnected(_ account: ClaudeAccount) -> Bool {
        states[account.id] == .connected || states[account.id] == .outdated
    }

    /// For menus.
    func title(of account: ClaudeAccount) -> String {
        isConnected(account) ? account.name : "\(account.name) (not connected)"
    }

    var needsUpdate: Bool { states.values.contains(.outdated) }

    /// New accounts appear when the shell has answered. One search at a time, and everyone waits for the same one.
    func refresh() async {
        if let running { return await running.value }
        let task = Task {
            await readStates()
            let search = search
            all = await Task.detached(priority: .utility) { search.run() }.value
            await readStates()
        }
        running = task
        await task.value
        running = nil
        searchedAt = Date()
    }

    /// For menus and sheets, which open often.
    func refreshIfOld() {
        if let searchedAt, Date().timeIntervalSince(searchedAt) < Self.searchGap { return }
        Task { await refresh() }
    }

    /// Only reads the settings files.
    func readStates() async {
        let accounts = Array(Set(all.map(\.settingsURL) + [chosen.settingsURL]))
        let found = await Task.detached(priority: .utility) {
            accounts.reduce(into: [String: ClaudeHooks.State]()) { result, url in
                let state = try? ClaudeSettingsFile(fileURL: url, now: Date()).prepare(connecting: true).state
                result[url.deletingLastPathComponent().path] = state
            }
        }.value
        states = found
    }
}
