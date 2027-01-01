import AgentCore
import Foundation

/// Starts Claude with the limits of a phone session: its own worktree and branch, the sandbox and the guard.
extension PhoneSessions {
    private struct Plan {
        var project: String
        var name: String
        var gitFolder: String
        /// The app's own folder, with the socket and the settings files.
        var privateFolder: String
        var task: String
    }

    func start(project: String, task: String) async -> Result<UUID, PhoneProblem> {
        switch await plan(project: project, task: task) {
        case .failure(let problem): return .failure(problem)
        case .success(let plan):
            switch await WorktreeMaker(runner: .shared).make(name: plan.name, main: plan.project) {
            case .failed(let text): return .failure(PhoneProblem(text: text))
            case .made(let path): return await open(plan, worktree: path)
            }
        }
    }

    /// Everything that can say no before a file is made.
    private func plan(project: String, task: String) async -> Result<Plan, PhoneProblem> {
        func no(_ text: String) -> Result<Plan, PhoneProblem> { .failure(PhoneProblem(text: text)) }
        guard projects.contains(project), GitPaths.exists(project) else { return no("This project is not on the list on the Mac.") }
        if let problem = PhonePrompt.problem(task) { return no(problem) }
        guard let socket = workspace.socketPath else { return no("Agent Terminal cannot hear Claude now. Restart it on the Mac.") }
        if let refusal = PhoneClaudeSettings.refusal(userSettings: await Self.contents(of: ClaudeConnection.settingsURL.path)) { return no(refusal) }
        let runner = GitRunner.shared
        guard let gitFolder = await runner.line(["rev-parse", "--path-format=absolute", "--git-common-dir"], in: project) else {
            return .failure(.gitDidNotAnswer)
        }
        let known = await runner.remoteBranches(in: project)
        let branches = Set(await runner.localBranches(in: project)).union((known?.commits).map { Set($0.keys) } ?? [])
        let name = WorktreeName.free(
            forTask: task, existingFolders: workspace.worktreeFolders(in: project), existingBranches: branches
        )
        // Without a remote, the usual names of shared branches still count.
        let remote = known ?? RemoteBranches(remote: "", commits: [:])
        guard !remote.isShared(WorktreeName.branchName(for: name)) else { return no("This would work on a shared branch.") }
        return .success(Plan(
            project: project, name: name, gitFolder: gitFolder,
            privateFolder: (socket as NSString).deletingLastPathComponent, task: task
        ))
    }

    private func open(_ plan: Plan, worktree: String) async -> Result<UUID, PhoneProblem> {
        let id = UUID()
        let file = URL(fileURLWithPath: plan.privateFolder).appendingPathComponent("phone").appendingPathComponent("\(id.uuidString).json")
        guard let token = PhoneSecret.random(bytes: 32),
              let settings = PhoneClaudeSettings.file(
                token: token, worktree: worktree, gitFolder: plan.gitFolder, privateFolder: plan.privateFolder
              ),
              let command = PhoneClaudeSettings.command(
                settingsPath: file.path, instructionsPath: Self.instructions(in: worktree)
              ),
              // Before Claude starts, because later it could already have changed something.
              let seal = await pullRequests.seal(of: worktree),
              await Self.write(settings, to: file)
        else {
            Log.phone.error("phone session not started reason=limits not ready")
            return .failure(PhoneProblem(text: "The limits of this session could not be set, so Claude was not started."))
        }
        add(Session(
            id: id, token: token, title: Self.title(of: plan.task), task: PromptRule.cleaned(plan.task), project: plan.project,
            worktree: worktree, branch: WorktreeName.branchName(for: plan.name), gitSeal: seal, settingsFile: file
        ))
        launch(plan, id: id, worktree: worktree, command: command)
        return .success(id)
    }

    /// Does not wait: the task is sent when Claude is ready, and that can take a minute.
    private func launch(_ plan: Plan, id: UUID, worktree: String, command: String) {
        let task = AgentTask(id: id, text: plan.task, projectFolder: plan.project, name: plan.name)
        workspace.dashboard?.tasks.add(task)
        _ = workspace.dashboard?.tasks.beginUserStart(id)
        Task {
            await workspace.launch(task, byUser: false, place: (folder: worktree, command: command)) { pane in
                update(id) { $0.pane = pane }
            }
        }
        Log.phone.info("phone session started id=\(id.uuidString.prefix(4), privacy: .public)")
    }

    private static func title(of task: String) -> String {
        let line = PromptRule.cleaned(task).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        return line.count > titleLength ? String(line.prefix(titleLength - 1)) + "…" : line
    }

    private static let titleLength = 70

    /// Without setting sources Claude does not read this file by itself.
    private static func instructions(in worktree: String) -> String? {
        ["CLAUDE.md", ".claude/CLAUDE.md"].map { (worktree as NSString).appendingPathComponent($0) }.first(where: GitPaths.exists)
    }

    /// Nil without a file. A file that cannot be read gives empty data, which is not valid JSON and so refuses the start.
    private nonisolated static func contents(of path: String) async -> Data? {
        guard GitPaths.exists(path) else { return nil }
        return FileManager.default.contents(atPath: path) ?? Data()
    }

    /// The token is in this file, so only the user may read it.
    private nonisolated static func write(_ settings: Data, to file: URL) async -> Bool {
        let folder = file.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        } catch {
            Log.phone.error("phone settings folder failed")
            return false
        }
        return FileManager.default.createFile(atPath: file.path, contents: settings, attributes: [.posixPermissions: 0o600])
    }
}
