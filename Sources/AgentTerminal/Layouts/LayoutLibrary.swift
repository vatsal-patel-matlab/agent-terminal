import AgentCore
import Foundation

/// The saved layouts, for the menu.
@MainActor
final class LayoutLibrary {
    private(set) var all: [SavedLayout] = []
    private(set) var isUnreadable = false
    let path: String
    private let file: LayoutFile

    init(url: URL) {
        path = url.path
        file = LayoutFile(url: url)
        refresh()
    }

    func refresh() {
        Task { await run { try await $0.load() } }
    }

    /// False when the file could not be read or written. Then it is as it was.
    func save(_ layout: SavedLayout) async -> Bool {
        await run { try await $0.save(layout) }
    }

    func delete(_ name: String) async -> Bool {
        await run { try await $0.delete(name) }
    }

    @discardableResult
    private func run(_ work: (LayoutFile) async throws -> [SavedLayout]) async -> Bool {
        do {
            all = try await work(file)
            isUnreadable = false
            return true
        } catch {
            isUnreadable = true
            Log.layouts.error("layouts file cannot be used")
            return false
        }
    }
}
