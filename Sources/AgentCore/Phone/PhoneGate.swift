import Foundation

public enum PhoneLimits {
    public static let port: UInt16 = 47615
    public static let maxBodyBytes = 64 * 1024
    public static let maxHeaderBytes = 16 * 1024
    public static let maxConnections = 16
    public static let requestSeconds: TimeInterval = 10
    public static let onSeconds: TimeInterval = 12 * 3600
    public static let codeSeconds: TimeInterval = 60
    public static let confirmSeconds: TimeInterval = 120
    public static let keyIdleSeconds: TimeInterval = 30 * 24 * 3600
    public static let wrongCodes = 5
    public static let requestsPerSecond = 20
}

/// The one check every phone request passes.
public enum PhoneGate {
    public struct Rule: Equatable, Sendable {
        public var host: String

        public init(host: String) {
            self.host = host
        }
    }

    public enum Pass: Equatable, Sendable {
        case page
        case pairing(login: String)
        case phone(id: UUID, login: String)
    }

    public static let cookieName = "__Host-agent-key"
    public static let loginHeader = "tailscale-user-login"

    /// Nil means refused. A missing value means no.
    public static func check(_ request: PhoneRequest, rule: Rule, phones: PairedPhones, now: Date) -> Pass? {
        // An empty or odd host in the settings must not match an empty or odd header.
        guard cleanHost(rule.host) == rule.host,
              request.headers["host"]?.lowercased() == rule.host,
              let login = request.headers[loginHeader], !login.isEmpty else { return nil }
        if request.method != "GET" {
            guard request.headers["origin"] == "https://" + rule.host else { return nil }
        }
        switch (request.method, request.path) {
        case ("GET", "/"):
            return .page
        case ("POST", "/pair"), ("POST", "/pair/status"):
            return .pairing(login: login)
        default:
            guard let key = request.cookie(cookieName),
                  let phone = phones.phone(key: key, now: now),
                  phone.login == login else { return nil }
            return .phone(id: phone.id, login: login)
        }
    }

    /// Takes "https://name.tail.ts.net/" or the bare name. Nil when it is not a Tailscale name.
    public static func cleanHost(_ typed: String) -> String? {
        var host = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let scheme = "https://"
        if host.hasPrefix(scheme) {
            host.removeFirst(scheme.count)
        }
        if host.hasSuffix("/") {
            host.removeLast()
        }
        guard host.hasSuffix(".ts.net"), host.utf8.count <= 253 else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let areFine = labels.allSatisfy { label in
            (1...63).contains(label.utf8.count) && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.utf8.allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x2D }
        }
        return areFine ? host : nil
    }
}

public struct PhoneRateLimit: Sendable {
    private var tokens = Double(PhoneLimits.requestsPerSecond)
    private var last: Date?

    public init() {}

    public mutating func allow(at now: Date) -> Bool {
        let most = Double(PhoneLimits.requestsPerSecond)
        // The Mac's clock can be set back, which must not take tokens away.
        let passed = max(0, last.map { now.timeIntervalSince($0) } ?? 0)
        tokens = min(most, tokens + passed * most)
        last = now
        guard tokens >= 1 else { return false }
        tokens -= 1
        return true
    }
}
