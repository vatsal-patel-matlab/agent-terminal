import AgentCore
import Foundation

/// Runs one Git process off the main thread, with a time limit and a 10 MB cap. The installer of updates runs here too.
enum GitProcess {
    /// Git, with settings that count only for this call, or another program with its own variables.
    enum Program: Sendable {
        case git(settings: [String])
        case other(variables: [String: String])
    }

    static func inBackground(_ work: @escaping @Sendable () -> GitResult) async -> GitResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
        }
    }

    static func run(
        gitPath: String, arguments: [String], directory: String, reading: Bool,
        timeout: TimeInterval, pathFolders: [String], program: Program = .git(settings: [])
    ) -> GitResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        var environment = environment(reading: reading, pathFolders: pathFolders)
        switch program {
        case .git(let settings):
            process.arguments = settings + prepared(arguments)
        case .other(let variables):
            process.arguments = arguments
            environment.merge(variables) { _, new in new }
        }
        process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
        } catch {
            return GitResult(exitCode: 127, stdout: Data(), stderr: "The program failed to start.", timedOut: false, truncated: false)
        }
        let box = OutputBox()
        let readers = [
            PipeReader(stdout) { box.append($0, stdout: true) },
            PipeReader(stderr) { box.append($0, stdout: false) },
        ]
        let timedOut = ProcessWait.finish(process, done: done, timeout: timeout)
        readers.forEach { $0.finish() }
        return GitResult(
            exitCode: timedOut || process.isRunning ? 124 : process.terminationStatus,
            stdout: box.stdout,
            stderr: String(decoding: box.stderr, as: UTF8.self),
            timedOut: timedOut,
            truncated: box.truncated
        )
    }

    /// The user's own Git settings must not change the output or start programs.
    private static func prepared(_ arguments: [String]) -> [String] {
        let settings = ["-c", "core.fsmonitor=false", "-c", "diff.suppressBlankEmpty=false"]
        guard arguments.first == "diff" else { return settings + arguments }
        let options = ["--no-ext-diff", "--no-textconv", "--no-color", "--src-prefix=a/", "--dst-prefix=b/"]
        return settings + ["diff"] + options + arguments.dropFirst()
    }

    private static func environment(reading: Bool, pathFolders: [String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let extra = pathFolders.joined(separator: ":")
        if let path = environment["PATH"], !path.isEmpty {
            environment["PATH"] = extra + ":" + path
        } else {
            environment["PATH"] = extra
        }
        environment["GIT_TERMINAL_PROMPT"] = "0"
        if reading {
            environment["GIT_OPTIONAL_LOCKS"] = "0"
        }
        return environment
    }
}

private final class OutputBox: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()
    private var cut = false

    var stdout: Data {
        lock.lock(); defer { lock.unlock() }
        return out
    }

    var stderr: Data {
        lock.lock(); defer { lock.unlock() }
        return err
    }

    var truncated: Bool {
        lock.lock(); defer { lock.unlock() }
        return cut
    }

    func append(_ chunk: Data, stdout: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if stdout {
            let room = GitLimits.maxOutputBytes - out.count
            if room <= 0 {
                cut = true
                return
            }
            if chunk.count > room {
                out.append(chunk.prefix(room))
                cut = true
            } else {
                out.append(chunk)
            }
        } else if err.count < GitLimits.maxOutputBytes {
            let room = GitLimits.maxOutputBytes - err.count
            err.append(chunk.prefix(room))
        }
    }
}
