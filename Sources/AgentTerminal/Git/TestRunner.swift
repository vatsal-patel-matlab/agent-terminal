import AgentCore
import Foundation

struct TestRunResult: Equatable {
    var exitCode: Int32?
    var output: String
    var timedOut: Bool
    var stopped: Bool

    var passed: Bool { exitCode == 0 && !timedOut && !stopped }
}

/// Runs the user's test command in a worktree, with its output while it runs.
@MainActor
final class TestRunner {
    var onOutput: ((String) -> Void)?
    private(set) var output = ""
    private let shell: String
    private var process: Process?
    private var stopRequested = false

    init(shell: String = ProcessInspection.loginShellPath()) {
        self.shell = shell
    }

    var running: Bool { process != nil }

    /// Only one run at a time. Nil when another one is still going.
    func run(command: String, in directory: String) async -> TestRunResult? {
        guard !running else { return nil }
        output = ""
        stopRequested = false
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-c", command]
        process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
        } catch {
            Log.git.error("tests did not start")
            return TestRunResult(exitCode: nil, output: "The test command did not start.", timedOut: false, stopped: false)
        }
        self.process = process
        let timedOut = await finish(process, pipe: pipe, done: done)
        self.process = nil
        let code = timedOut ? nil : process.terminationStatus
        Log.git.info("tests finished exit=\(code ?? -1, privacy: .public) timedOut=\(timedOut, privacy: .public)")
        return TestRunResult(exitCode: code, output: output, timedOut: timedOut, stopped: stopRequested)
    }

    func stop() {
        guard let process else { return }
        stopRequested = true
        ProcessWait.end(process, with: SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ProcessWait.end(process, with: SIGKILL) }
    }

    private func finish(_ process: Process, pipe: Pipe, done: DispatchSemaphore) async -> Bool {
        let reader = PipeReader(pipe) { chunk in
            let text = String(decoding: chunk, as: UTF8.self)
            DispatchQueue.main.async { [weak self] in self?.append(text) }
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let timedOut = ProcessWait.finish(process, done: done, timeout: GitLimits.testTimeout)
                reader.finish()
                // After the last piece of output, which also goes through the main queue.
                DispatchQueue.main.async { continuation.resume(returning: timedOut) }
            }
        }
    }

    private func append(_ text: String) {
        output = String((output + text).suffix(Self.shownCharacters))
        onOutput?(output)
    }

    /// The end of the output says what failed.
    private static let shownCharacters = 20_000
}
