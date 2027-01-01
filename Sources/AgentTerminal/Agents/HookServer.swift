import AgentCore
import Darwin
import Foundation
import Network

/// Sends a hook reply once. A second call does nothing.
final class HookReply: @unchecked Sendable {
    private let lock = NSLock()
    private var sent = false
    private var held = false
    private let sendBody: (Data) -> Void
    var onClosed: (() -> Void)?
    var onExpired: (() -> Void)?

    init(sendBody: @escaping (Data) -> Void) {
        self.sendBody = sendBody
    }

    var isHeld: Bool {
        lock.lock()
        defer { lock.unlock() }
        return held
    }

    func hold() {
        lock.lock()
        held = true
        lock.unlock()
    }

    func send(_ body: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !sent else { return }
        sent = true
        sendBody(body)
    }
}

final class HookServer {
    /// Called on the main thread with a complete request.
    var onRequest: ((String, Data, Bool, HookReply) -> Void)?
    /// A command for the browser of a pane. Also on the main thread.
    var onBrowserRequest: ((String, Data, HookReply) -> Void)?
    /// What Claude told its status line. Also on the main thread.
    var onStatusReport: ((String, Data) -> Void)?
    private let queue = DispatchQueue(label: "dev.agentterminal.hooks")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: HookConnection] = [:]
    private var createdSocket = false
    private(set) var socketPath: String?

    func start() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AgentTerminal", isDirectory: true)
        let path = folder.appendingPathComponent("agent.sock").path
        guard path.utf8.count <= 103 else {
            Log.hooks.error("socket path too long")
            return
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        } catch {
            Log.hooks.error("socket folder failed")
            return
        }
        if FileManager.default.fileExists(atPath: path) {
            if !isUnixSocket(path) {
                Log.hooks.error("socket path exists and is not a socket")
                return
            }
            if isLiveUnixSocket(path) {
                Log.hooks.error("another instance is using the socket")
                return
            }
            try? FileManager.default.removeItem(atPath: path)
        }
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: path)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                self?.handleListener(state, path: path)
            }
            self.listener = listener
            socketPath = path
            createdSocket = true
            listener.start(queue: queue)
        } catch {
            Log.hooks.error("socket listener failed")
            socketPath = nil
            createdSocket = false
        }
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            connections.values.forEach { $0.close() }
            connections.removeAll()
            if createdSocket, let socketPath {
                try? FileManager.default.removeItem(atPath: socketPath)
            }
            createdSocket = false
        }
    }

    private func handleListener(_ state: NWListener.State, path: String) {
        switch state {
        case .ready:
            chmod(path, 0o755)
            Log.hooks.info("socket ready")
        case .failed:
            Log.hooks.error("socket listener failed")
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        let hook = HookConnection(connection: connection, queue: queue, server: self) { [weak self] hook in
            self?.connections[ObjectIdentifier(hook)] = nil
        }
        connections[ObjectIdentifier(hook)] = hook
        hook.start()
    }

    private func isUnixSocket(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFSOCK
    }

    private func isLiveUnixSocket(_ path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let copied = withUnsafeMutableBytes(of: &addr.sun_path) { raw -> Bool in
            path.withCString { cString in
                let length = strlen(cString) + 1
                guard length <= raw.count else { return false }
                raw.copyMemory(from: UnsafeRawBufferPointer(start: cString, count: length))
                return true
            }
        }
        guard copied else { return false }
        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        return result == 0
    }
}

private final class HookConnection {
    /// The app lets go before Claude's hook timeout.
    static let holdSeconds: TimeInterval = 580

    private let connection: NWConnection
    private let queue: DispatchQueue
    private weak var server: HookServer?
    private let onClose: (HookConnection) -> Void
    private var reader = HookRequestReader()
    private var finished = false
    private var holding = false
    private var reply: HookReply?

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        server: HookServer,
        onClose: @escaping (HookConnection) -> Void
    ) {
        self.connection = connection
        self.queue = queue
        self.server = server
        self.onClose = onClose
    }

    func start() {
        connection.start(queue: queue)
        receive()
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, !self.finished, !self.holding else { return }
            Log.hooks.debug("connection timed out")
            self.close()
        }
    }

    func close() {
        guard !finished else { return }
        finished = true
        connection.cancel()
        if holding {
            DispatchQueue.main.async { [reply] in
                reply?.onClosed?()
            }
        }
        onClose(self)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, !self.finished else { return }
            if let error {
                Log.hooks.error("connection read failed \(String(describing: error), privacy: .public)")
                self.close()
                return
            }
            if self.holding {
                if isComplete || data == nil || data?.isEmpty == true {
                    self.close()
                } else {
                    self.receive()
                }
                return
            }
            if let data, !data.isEmpty {
                self.handle(self.reader.append(data))
                return
            }
            if isComplete {
                self.close()
            }
        }
    }

    private func handle(_ result: HookRequestReader.Result) {
        switch result {
        case .needMore:
            receive()
        case .complete(let paneID, let body, let canAnswer):
            deliver { $0.onRequest?(paneID, body, canAnswer, $1) }
        case .browser(let paneID, let body):
            deliver { $0.onBrowserRequest?(paneID, body, $1) }
        case .status(let paneID, let body):
            deliver { server, _ in server.onStatusReport?(paneID, body) }
        case .bad(let status):
            write(status: status, body: Data())
        }
    }

    private func deliver(_ request: @escaping (HookServer, HookReply) -> Void) {
        let reply = HookReply { [weak self] body in
            self?.queue.async { self?.write(status: 200, body: body) }
        }
        self.reply = reply
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            MainActor.assumeIsolated {
                if let server = self.server { request(server, reply) }
                if !reply.isHeld {
                    reply.send(Data())
                }
            }
            self.queue.async {
                if reply.isHeld {
                    self.beginHold(reply)
                }
            }
        }
    }

    private func beginHold(_ reply: HookReply) {
        guard !finished else { return }
        holding = true
        receive()
        queue.asyncAfter(deadline: .now() + Self.holdSeconds) { [weak self] in
            guard let self, !self.finished, self.holding else { return }
            reply.send(Data())
            DispatchQueue.main.async {
                reply.onExpired?()
            }
        }
    }

    private func write(status: Int, body: Data) {
        guard !finished else { return }
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 413: reason = "Payload Too Large"
        default: reason = "Bad Request"
        }
        let text = "HTTP/1.1 \(status) \(reason)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(text.utf8)
        payload.append(body)
        connection.send(content: payload, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.close()
        })
    }
}
