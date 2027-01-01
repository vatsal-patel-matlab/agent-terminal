import Foundation

public struct PhoneRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    /// Names are lowercased.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }

    /// Nil when the cookie is missing, or sent twice, because then it is unclear which one counts.
    public func cookie(_ name: String) -> String? {
        let values = (headers["cookie"] ?? "").split(separator: ";").compactMap { pair -> String? in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name else { return nil }
            return parts[1].trimmingCharacters(in: .whitespaces)
        }
        return values.count == 1 ? values.first : nil
    }
}

public struct PhoneResponse: Equatable, Sendable {
    public var status: Int
    public var contentType: String
    public var body: Data
    public var headers: [String: String]

    public init(status: Int, contentType: String, body: Data, headers: [String: String] = [:]) {
        self.status = status
        self.contentType = contentType
        self.body = body
        self.headers = headers
    }

    public static func json(_ object: [String: Any], status: Int = 200) -> PhoneResponse {
        // JSONSerialization stops the whole app on an invalid object, so ask first.
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return PhoneResponse(status: 500, contentType: jsonType, body: Data(#"{"error":"Something went wrong."}"#.utf8))
        }
        return PhoneResponse(status: status, contentType: jsonType, body: data)
    }

    public static func problem(_ status: Int, _ text: String) -> PhoneResponse {
        json(["error": text], status: status)
    }

    /// The hashes are base64 SHA-256, with or without "sha256-" in front.
    public static func html(_ page: String, scriptHash: String, styleHash: String) -> PhoneResponse {
        let policy = [
            "default-src 'none'",
            "script-src \(source(scriptHash))",
            "style-src \(source(styleHash))",
            "connect-src 'self'",
            "base-uri 'none'",
            "form-action 'none'",
            "frame-ancestors 'none'",
        ].joined(separator: "; ")
        return PhoneResponse(
            status: 200,
            contentType: "text/html; charset=utf-8",
            body: Data(page.utf8),
            headers: ["Content-Security-Policy": policy]
        )
    }

    public func encoded() -> Data {
        let fixed = [
            ("Content-Type", contentType),
            ("Content-Length", String(body.count)),
            ("Connection", "close"),
            ("Cache-Control", "no-store"),
            ("X-Content-Type-Options", "nosniff"),
            ("Referrer-Policy", "no-referrer"),
            ("X-Frame-Options", "DENY"),
        ]
        let fixedNames = Set(fixed.map { $0.0.lowercased() })
        let extra = headers.sorted { $0.key < $1.key }.filter { !fixedNames.contains($0.key.lowercased()) }
        var head = "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Status")\r\n"
        for (name, value) in fixed + extra.map({ ($0.key, $0.value) })
        where HTTPText.isToken(name) && HTTPText.isValue(value) {
            // The check above keeps a line break in a value from starting a new header.
            head += "\(name): \(value)\r\n"
        }
        return Data((head + "\r\n").utf8) + body
    }

    private static func source(_ hash: String) -> String {
        hash.hasPrefix("sha256-") ? "'\(hash)'" : "'sha256-\(hash)'"
    }

    private static let jsonType = "application/json; charset=utf-8"

    private static let reasons = [
        200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed",
        408: "Request Timeout", 409: "Conflict", 411: "Length Required", 413: "Content Too Large",
        415: "Unsupported Media Type", 429: "Too Many Requests", 431: "Request Header Fields Too Large",
        500: "Internal Server Error", 503: "Service Unavailable",
    ]
}

/// Stricter than HTTP asks for. Two programs that read one odd request differently is how checks get skipped.
public struct PhoneRequestReader {
    public enum Result: Equatable, Sendable {
        case needMore
        case complete(PhoneRequest)
        case bad(status: Int)
    }

    private struct Problem: Error {
        var status = 400
    }

    private var buffer = Data()
    private var outcome: Result?

    public init() {}

    public mutating func append(_ data: Data) -> Result {
        if let outcome {
            return outcome
        }
        buffer.append(contentsOf: data)
        let result: Result
        do {
            result = try parse()
        } catch {
            result = .bad(status: (error as? Problem)?.status ?? 400)
        }
        if case .needMore = result {
            return result
        }
        outcome = result
        buffer = Data()
        return result
    }

    private func parse() throws -> Result {
        guard let separator = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            guard buffer.count <= PhoneLimits.maxHeaderBytes else { throw Problem(status: 431) }
            return .needMore
        }
        let head = buffer[buffer.startIndex..<separator.lowerBound]
        guard head.count <= PhoneLimits.maxHeaderBytes else { throw Problem(status: 431) }
        guard let text = String(data: Data(head), encoding: .utf8) else { throw Problem() }
        let lines = text.split(separator: "\r\n", omittingEmptySubsequences: false).map(String.init)
        // Also refuses a lone CR or LF, NUL, and anything that is not ASCII.
        guard let first = lines.first, lines.allSatisfy(HTTPText.isValue) else { throw Problem() }

        var request = try Self.requestLine(first)
        request.headers = try Self.headers(lines.dropFirst())
        let length = try Self.bodyLength(request)
        let body = buffer[separator.upperBound...]
        if body.count < length {
            return .needMore
        }
        // One request for each connection, so extra bytes are never right.
        guard body.count == length else { throw Problem() }
        request.body = Data(body)
        return .complete(request)
    }

    private static func requestLine(_ line: String) throws -> PhoneRequest {
        let parts = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[2] == "HTTP/1.1" else { throw Problem() }
        guard ["GET", "POST"].contains(parts[0]) else { throw Problem(status: 405) }
        // Our own addresses need nothing else. This refuses queries, fragments and "%" codes.
        guard parts[1].hasPrefix("/"), parts[1].utf8.allSatisfy({
            HTTPText.isLetterOrDigit($0) || "/-_.".utf8.contains($0)
        }) else { throw Problem() }
        return PhoneRequest(method: parts[0], path: parts[1])
    }

    private static func headers(_ lines: ArraySlice<String>) throws -> [String: String] {
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { throw Problem() }
            // A folded line starts with a space, so its name is not a token.
            let name = line[..<colon].lowercased()
            guard HTTPText.isToken(name) else { throw Problem() }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let earlier = headers[name] {
                guard !onlyOnce.contains(name) else { throw Problem() }
                headers[name] = earlier + ", " + value
            } else {
                headers[name] = value
            }
        }
        return headers
    }

    private static func bodyLength(_ request: PhoneRequest) throws -> Int {
        guard request.headers["transfer-encoding"] == nil else { throw Problem() }
        guard let text = request.headers["content-length"] else {
            guard request.method == "GET" else { throw Problem(status: 411) }
            return 0
        }
        guard !text.isEmpty, text.utf8.allSatisfy({ (0x30...0x39).contains($0) }), let length = Int(text) else {
            throw Problem()
        }
        guard length <= PhoneLimits.maxBodyBytes else { throw Problem(status: 413) }
        guard length == 0 || request.method == "POST" else { throw Problem() }
        return length
    }

    private static let onlyOnce: Set<String> = [
        "host", "content-length", "content-type", "origin", "cookie", "transfer-encoding", PhoneGate.loginHeader,
    ]
}

private enum HTTPText {
    static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
    }

    static func isToken(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { isLetterOrDigit($0) || "!#$%&'*+-.^_`|~".utf8.contains($0) }
    }

    /// Printable ASCII and tab.
    static func isValue(_ text: String) -> Bool {
        text.utf8.allSatisfy { (0x20...0x7E).contains($0) || $0 == 0x09 }
    }
}
