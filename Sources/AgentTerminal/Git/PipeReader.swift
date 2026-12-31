import Darwin
import Foundation

/// Reads a pipe on its own thread until it closes.
/// A program can leave a child behind that keeps the pipe open, so `finish` never waits long.
final class PipeReader: @unchecked Sendable {
    private static let pollMilliseconds: Int32 = 50
    private static let graceAfterExit: TimeInterval = 1

    private let handle: FileHandle
    private let onData: @Sendable (Data) -> Void
    private let done = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var exitedAt: Date?

    init(_ pipe: Pipe, onData: @escaping @Sendable (Data) -> Void) {
        handle = pipe.fileHandleForReading
        self.onData = onData
        Thread.detachNewThread { [self] in
            readAll()
            done.signal()
        }
    }

    /// Call off the main thread, after the program ended. Everything it wrote was then passed on.
    func finish() {
        lock.withLock { exitedAt = Date() }
        done.wait()
    }

    private func readAll() {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            var item = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&item, 1, Self.pollMilliseconds)
            let exited = lock.withLock { exitedAt }
            if let exited, ready == 0 || Date().timeIntervalSince(exited) > Self.graceAfterExit { return }
            guard ready > 0 else { continue }
            let count = read(handle.fileDescriptor, &buffer, buffer.count)
            guard count > 0 else { return }
            onData(Data(buffer[0 ..< count]))
        }
    }
}

/// Waits for a program, and ends it with all its children when the time is up.
enum ProcessWait {
    /// Returns true when the time was up. Call off the main thread, with `done` set before `run`.
    static func finish(_ process: Process, done: DispatchSemaphore, timeout: TimeInterval) -> Bool {
        guard done.wait(timeout: .now() + timeout) == .timedOut else { return false }
        end(process, with: SIGTERM)
        if done.wait(timeout: .now() + 2) == .timedOut {
            end(process, with: SIGKILL)
            _ = done.wait(timeout: .now() + 1)
        }
        return true
    }

    /// `Process` starts every program as its own group, so this also reaches what it started.
    static func end(_ process: Process, with signal: Int32) {
        guard process.isRunning, process.processIdentifier > 0 else { return }
        kill(-process.processIdentifier, signal)
    }
}
