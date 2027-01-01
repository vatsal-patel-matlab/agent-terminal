import AgentCore
import Foundation
import Network

/// A small web server that only this Mac can reach. Tailscale passes the phone's requests on to it.
/// It knows nothing about keys: the handler decides about every request.
final class PhoneServer: @unchecked Sendable {
    typealias Handler = @MainActor (PhoneRequest) async -> PhoneResponse

    private let handler: Handler
    private let queue = DispatchQueue(label: "dev.agentterminal.phone")
    // Used only on `queue`.
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: PhoneConnection] = [:]

    init(handler: @escaping @MainActor (PhoneRequest) async -> PhoneResponse) {
        self.handler = handler
    }

    func start(onFailed: @escaping @MainActor () -> Void) {
        queue.async { self.listen(onFailed: onFailed) }
    }

    /// Everything is closed when this returns.
    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            connections.values.forEach { $0.close() }
            connections.removeAll()
        }
    }

    private func listen(onFailed: @escaping @MainActor () -> Void) {
        guard listener == nil else { return }
        do {
            guard let port = NWEndpoint.Port(rawValue: PhoneLimits.port) else { return }
            let parameters = NWParameters.tcp
            // Never another address: the Wi-Fi must not reach this.
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
            // Without this, turning it off and on again fails until macOS frees the port.
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] in self?.accept($0) }
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, let listener, listener === self.listener else { return }
                self.handle(state, onFailed: onFailed)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            fail(onFailed)
        }
    }

    private func handle(_ state: NWListener.State, onFailed: @escaping @MainActor () -> Void) {
        switch state {
        case .ready:
            Log.phone.info("phone server ready")
        case .waiting, .failed:
            listener?.cancel()
            listener = nil
            fail(onFailed)
        default:
            break
        }
    }

    private func fail(_ onFailed: @escaping @MainActor () -> Void) {
        Log.phone.error("phone server could not listen")
        Task { @MainActor in onFailed() }
    }

    private func accept(_ connection: NWConnection) {
        guard listener != nil, connections.count < PhoneLimits.maxConnections else {
            Log.phone.debug("phone connection refused, too many are open")
            connection.cancel()
            return
        }
        let phone = PhoneConnection(connection: connection, queue: queue, handler: handler) { [weak self] closed in
            self?.connections[ObjectIdentifier(closed)] = nil
        }
        connections[ObjectIdentifier(phone)] = phone
        phone.start()
    }
}

/// One request and one answer, then it closes. Everything here runs on the server's queue.
private final class PhoneConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let handler: PhoneServer.Handler
    private let onClose: (PhoneConnection) -> Void
    private var reader = PhoneRequestReader()
    private var isClosed = false
    private var hasRequest = false

    init(
        connection: NWConnection,
        queue: DispatchQueue,
        handler: @escaping PhoneServer.Handler,
        onClose: @escaping (PhoneConnection) -> Void
    ) {
        self.connection = connection
        self.queue = queue
        self.handler = handler
        self.onClose = onClose
    }

    func start() {
        connection.start(queue: queue)
        receive()
        queue.asyncAfter(deadline: .now() + PhoneLimits.requestSeconds) { [weak self] in
            // Making a pull request can take longer, so only the reading has this limit.
            guard let self, !self.isClosed, !self.hasRequest else { return }
            Log.phone.debug("phone request timed out")
            self.close()
        }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        connection.cancel()
        onClose(self)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isClosed else { return }
            guard error == nil, let data, !data.isEmpty else {
                self.close()
                return
            }
            self.handle(self.reader.append(data), isLast: isComplete)
        }
    }

    private func handle(_ result: PhoneRequestReader.Result, isLast: Bool) {
        switch result {
        case .needMore:
            if isLast { close() } else { receive() }
        case .bad(let status):
            hasRequest = true
            write(.problem(status, "This request is not valid."))
        case .complete(let request):
            hasRequest = true
            Task { @MainActor [handler, queue, weak self] in
                let response = await handler(request)
                queue.async { self?.write(response) }
            }
        }
    }

    private func write(_ response: PhoneResponse) {
        guard !isClosed else { return }
        connection.send(content: response.encoded(), isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.close()
        })
        // A reader that never reads must not keep its place.
        queue.asyncAfter(deadline: .now() + PhoneLimits.requestSeconds) { [weak self] in self?.close() }
    }
}
