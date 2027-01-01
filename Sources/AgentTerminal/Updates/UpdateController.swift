import AgentCore
import AppKit

/// Looks for new versions and installs one, only after a click.
@MainActor
final class UpdateController: ObservableObject {
    enum Step: Equatable {
        case idle
        case checking
        case downloading
        case failed(String)
    }

    enum Moment {
        case now
        case atQuit
    }

    /// How the controller reaches the outside. Tests pass their own.
    struct Actions {
        var fetch: @Sendable () async throws -> Data
        var download: @Sendable (AppVersion) async -> Result<String, UpdateProblem>
        var quit: @MainActor () -> Void
        var replace: @MainActor (_ staged: String, _ reopen: Bool) -> Void
    }

    static let automaticKey = "checksForUpdates"
    private static let pause: Duration = .seconds(6 * 60 * 60)

    let current: AppVersion?
    let mayReplace: Bool
    @Published private(set) var releases: [AppRelease] = []
    @Published private(set) var step = Step.idle
    @Published private(set) var installsAtQuit = false
    @Published var isAutomatic: Bool {
        didSet { defaults.set(isAutomatic, forKey: Self.automaticKey) }
    }

    var onChange: (() -> Void)?
    private let actions: Actions
    private let defaults: UserDefaults
    private var staged: (version: AppVersion, path: String)?
    private var reopens = false
    private var timer: Task<Void, Never>?

    init(current: AppVersion?, mayReplace: Bool, actions: Actions, defaults: UserDefaults) {
        self.current = current
        self.mayReplace = mayReplace
        self.actions = actions
        self.defaults = defaults
        isAutomatic = defaults.object(forKey: Self.automaticKey) as? Bool ?? true
    }

    deinit { timer?.cancel() }

    var newer: [AppRelease] { UpdateRule.newer(in: releases, than: current) }

    func start() {
        timer = Task { [weak self] in
            while !Task.isCancelled {
                if self?.isAutomatic == true { await self?.check(asked: false) }
                do { try await Task.sleep(for: Self.pause) } catch { return }
            }
        }
    }

    /// A check that nobody asked for fails quietly.
    func check(asked: Bool) async {
        guard step != .checking, step != .downloading else { return }
        step = .checking
        let found = try? await actions.fetch()
        if let list = found.flatMap(AppRelease.read) {
            releases = list
            step = .idle
            Log.updates.info("checked releases=\(list.count, privacy: .public) newer=\(self.newer.count, privacy: .public)")
        } else {
            step = asked ? .failed("GitHub did not answer. Try again later.") : .idle
            Log.updates.error("check failed")
        }
        onChange?()
    }

    func install(_ moment: Moment) async {
        guard mayReplace, let version = newer.first?.version, step != .checking, step != .downloading else { return }
        if staged?.version != version {
            step = .downloading
            switch await actions.download(version) {
            case .success(let path):
                staged = (version, path)
                step = .idle
            case .failure(let problem):
                step = .failed(problem.text)
                Log.updates.error("download failed version=\(version, privacy: .public)")
                return
            }
        }
        switch moment {
        case .atQuit:
            installsAtQuit = true
        case .now:
            reopens = true
            actions.quit()
            // Still here, so the user chose to keep the app open.
            reopens = false
        }
    }

    func cancelInstallAtQuit() {
        installsAtQuit = false
    }

    /// Call when the app is really closing.
    func appWillClose() {
        guard let staged, reopens || installsAtQuit else { return }
        actions.replace(staged.path, reopens)
    }
}

extension UpdateController {
    private static let list = "https://api.github.com/repos/vatsal-patel-matlab/agent-terminal/releases?per_page=30"

    static func live() -> UpdateController {
        UpdateController(
            current: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init),
            mayReplace: UpdateRule.mayReplace(
                appPath: Bundle.main.bundlePath, home: FileManager.default.homeDirectoryForCurrentUser.path
            ),
            actions: Actions(
                fetch: fetchReleases, download: UpdateInstaller.download, quit: { NSApp.terminate(nil) },
                replace: { UpdateInstaller.replaceAfterQuit(with: $0, reopen: $1) }
            ),
            defaults: .standard
        )
    }

    @Sendable private static func fetchReleases() async throws -> Data {
        guard let url = URL(string: list) else { throw URLError(.badURL) }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
