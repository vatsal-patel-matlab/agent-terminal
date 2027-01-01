import Foundation

/// The chat of one phone session. Kept in memory only and never logged.
public struct PhoneTranscript: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public enum Role: String, Sendable {
            case you, claude
        }

        public let id: String
        public let role: Role
        public var text: String
        public let at: Date

        public init(id: String, role: Role, text: String, at: Date) {
            self.id = id
            self.role = role
            self.text = text
            self.at = at
        }
    }

    private static let maxItems = 200
    private static let maxCharacters = 100_000

    public private(set) var items: [Item] = []
    /// The text batches of each message by their index, because they can arrive in any order.
    private var parts: [String: [Int: String]] = [:]
    private var lastNumber = 0
    /// The last text from Stop, while the live batches have not shown all of it.
    private var stopItem: Item?

    public init() {}

    public mutating func apply(_ event: HookEvent, at now: Date) {
        guard event.isMainAgent else { return }
        switch event.kind {
        case .userPromptSubmit:
            stopItem = nil
            guard let text = event.promptText, !text.isEmpty else { return }
            items.append(newItem(.you, text, at: now))
        case .messageDisplay(let part):
            add(part, at: now)
            removeRepeatedStop()
        case .stop:
            guard let text = event.lastMessage, !Self.squeezed(text).isEmpty else { return }
            let item = newItem(.claude, text, at: now)
            stopItem = item
            items.append(item)
            removeRepeatedStop()
        default:
            return
        }
        trim()
    }

    private mutating func add(_ part: PhoneMessagePart, at now: Date) {
        var batches = parts[part.messageID] ?? [:]
        guard batches.values.reduce(0, { $0 + $1.count }) < Self.maxCharacters else { return }
        batches[part.index] = part.delta
        parts[part.messageID] = batches
        let text = Self.cut(batches.sorted { $0.key < $1.key }.map(\.value).joined())
        if let index = items.lastIndex(where: { $0.id == part.messageID }) {
            items[index].text = text
        } else if !Self.squeezed(text).isEmpty {
            items.append(Item(id: part.messageID, role: .claude, text: text, at: now))
        }
    }

    /// Stop can arrive before the last batches, so this also runs after each batch.
    private mutating func removeRepeatedStop() {
        guard let stopItem else { return }
        let start = items.lastIndex { $0.role == .you }.map { $0 + 1 } ?? 0
        let said = items[start...].filter { $0.id != stopItem.id }.map(\.text).joined()
        guard Self.squeezed(said).hasSuffix(Self.squeezed(stopItem.text)) else { return }
        items.removeAll { $0.id == stopItem.id }
        self.stopItem = nil
    }

    private mutating func trim() {
        guard items.count > Self.maxItems else { return }
        items.removeFirst(items.count - Self.maxItems)
        let kept = Set(items.map(\.id))
        parts = parts.filter { kept.contains($0.key) }
    }

    private mutating func newItem(_ role: Item.Role, _ text: String, at now: Date) -> Item {
        lastNumber += 1
        return Item(id: "\(role.rawValue)-\(lastNumber)", role: role, text: Self.cut(text), at: now)
    }

    private static func cut(_ text: String) -> String {
        String(text.prefix(maxCharacters))
    }

    /// Stop and the live batches can differ in spaces and line ends.
    private static func squeezed(_ text: String) -> String {
        String(text.filter { !$0.isWhitespace })
    }
}
