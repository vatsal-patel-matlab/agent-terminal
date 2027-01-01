import AgentCore
import Foundation

/// The saved layouts or prompts, for their menu.
@MainActor
final class SavedItemLibrary<Item: SavedItem> {
    private(set) var all: [Item] = []
    private(set) var isUnreadable = false
    let path: String
    private let file: SavedItemFile<Item>

    init() {
        let url = PrivateFile.inSupportFolder(Item.fileName)
        path = url.path
        file = SavedItemFile(url: url)
        refresh()
    }

    func refresh() {
        Task { await run { try await $0.load() } }
    }

    /// False when the file could not be read or written. Then it is as it was.
    func save(_ item: Item) async -> Bool {
        await run { try await $0.save(item) }
    }

    func delete(_ name: String) async -> Bool {
        await run { try await $0.delete(name) }
    }

    @discardableResult
    private func run(_ work: (SavedItemFile<Item>) async throws -> [Item]) async -> Bool {
        do {
            all = try await work(file)
            isUnreadable = false
            return true
        } catch {
            isUnreadable = true
            Log.app.error("saved items cannot be used file=\(Item.fileName, privacy: .public)")
            return false
        }
    }
}
