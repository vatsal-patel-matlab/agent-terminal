import Foundation

public struct PaneID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: UUID

    public init() {
        rawValue = UUID()
    }

    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }

    public init?(uuidString: String) {
        guard let uuid = UUID(uuidString: uuidString) else { return nil }
        rawValue = uuid
    }

    public var description: String {
        rawValue.uuidString.prefix(4).lowercased()
    }
}
