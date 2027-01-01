import AgentCore
import Foundation

struct UpdateProblem: Error, Equatable {
    let text: String
}

/// Runs the installer script that is inside this app, so an update never runs a script it just downloaded.
enum UpdateInstaller {
    private static let downloadTimeout: TimeInterval = 660

    private static var script: String? {
        Bundle.main.path(forResource: "install", ofType: "sh")
    }

    /// Downloads and checks a version. Gives the path of the new app; the installed one is not touched.
    @Sendable static func download(_ version: AppVersion) async -> Result<String, UpdateProblem> {
        guard let script else { return .failure(UpdateProblem(text: "The installer is missing from this copy of the app.")) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agent-terminal-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return .failure(UpdateProblem(text: "No folder could be made for the download."))
        }
        let result = await GitProcess.inBackground {
            GitProcess.run(
                gitPath: "/bin/bash", arguments: [script, "stage", folder.path, version.description], directory: folder.path,
                reading: false, timeout: downloadTimeout, pathFolders: GitRunner.searchFolders,
                // Empty means this project's own releases, whatever the app was started with.
                program: .other(variables: ["AGENT_TERMINAL_RELEASES": ""])
            )
        }
        guard result.exitCode == 0 else {
            try? FileManager.default.removeItem(at: folder)
            return .failure(UpdateProblem(text: result.timedOut ? "The download took too long." : result.message))
        }
        return .success(folder.appendingPathComponent("AgentTerminal.app").path)
    }

    /// Starts the script that waits for this app to end and then replaces it.
    static func replaceAfterQuit(with staged: String, reopen: Bool) {
        guard let script else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [
            script, "swap", staged, Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier), reopen ? "1" : "0",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            Log.updates.info("replacing the app after it closed reopen=\(reopen, privacy: .public)")
        } catch {
            Log.updates.error("the installer did not start")
        }
    }
}
