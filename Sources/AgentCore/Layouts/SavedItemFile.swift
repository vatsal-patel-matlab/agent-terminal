import Foundation

/// Something that the user saved under a name.
public protocol SavedItem: Codable, Sendable {
    static var fileName: String { get }
    var name: String { get }
}

/// The saved items of one kind. Each change reads the file again first, so a file that cannot be read is never written over.
public actor SavedItemFile<Item: SavedItem> {
    private let file: PrivateFile

    public init(url: URL) {
        file = PrivateFile(url: url)
    }

    public func load() throws -> [Item] {
        try file.load([Item].self) ?? []
    }

    /// An item with the same name is replaced.
    public func save(_ item: Item) throws -> [Item] {
        try change { $0.filter { $0.name != item.name } + [item] }
    }

    public func delete(_ name: String) throws -> [Item] {
        try change { $0.filter { $0.name != name } }
    }

    private func change(_ edit: ([Item]) -> [Item]) throws -> [Item] {
        let items = edit(try load()).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        try file.save(items)
        return items
    }
}
