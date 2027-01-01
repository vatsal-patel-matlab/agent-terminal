import CryptoKit
import Foundation
import Security

public struct PairedPhone: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var login: String
    public var name: String
    /// SHA-256 in hex. The key itself is only on the phone.
    public var keyHash: String
    public var pairedAt: Date
    public var lastUsedAt: Date

    public init(id: UUID = UUID(), login: String, name: String, keyHash: String, pairedAt: Date, lastUsedAt: Date) {
        self.id = id
        self.login = login
        self.name = name
        self.keyHash = keyHash
        self.pairedAt = pairedAt
        self.lastUsedAt = lastUsedAt
    }

    fileprivate func isFresh(at now: Date) -> Bool {
        // Both directions, so a date far in the future does not make a key that never ends.
        abs(now.timeIntervalSince(lastUsedAt)) < PhoneLimits.keyIdleSeconds
    }
}

public struct PairedPhones: Codable, Equatable, Sendable {
    public private(set) var list: [PairedPhone] = []

    public init() {}

    @discardableResult
    public mutating func add(login: String, name: String, keyHash: String, now: Date) -> PairedPhone {
        let phone = PairedPhone(login: login, name: name, keyHash: keyHash, pairedAt: now, lastUsedAt: now)
        list.append(phone)
        return phone
    }

    public mutating func remove(_ id: UUID) {
        list.removeAll { $0.id == id }
    }

    public func phone(key: String, now: Date) -> PairedPhone? {
        let hash = PhoneSecret.hash(key)
        return list.first { PhoneSecret.same($0.keyHash, hash) && $0.isFresh(at: now) }
    }

    public mutating func markUsed(_ id: UUID, now: Date) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].lastUsedAt = now
    }

    public mutating func dropOld(now: Date) {
        list.removeAll { !$0.isFresh(at: now) }
    }
}

public enum PhoneSecret {
    /// Lowercase hex. Nil when macOS gives no random bytes; never fall back to a weaker source.
    public static func random(bytes count: Int) -> String? {
        guard count > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { return nil }
        return hex(bytes)
    }

    public static func hash(_ text: String) -> String {
        hex(SHA256.hash(data: Data(text.utf8)))
    }

    /// Always looks at every byte, so the time taken does not tell how much was right.
    public static func same(_ a: String, _ b: String) -> Bool {
        let left = Array(a.utf8)
        let right = Array(b.utf8)
        guard left.count == right.count else { return false }
        return zip(left, right).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
