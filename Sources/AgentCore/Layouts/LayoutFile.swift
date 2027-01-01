import Foundation

/// The saved layouts. Each change reads the file again first, so a file that cannot be read is never written over.
public actor LayoutFile {
    public static let fileName = "layouts.json"

    private let file: PrivateFile

    public init(url: URL) {
        file = PrivateFile(url: url)
    }

    public func load() throws -> [SavedLayout] {
        try file.load([SavedLayout].self) ?? []
    }

    /// A layout with the same name is replaced.
    public func save(_ layout: SavedLayout) throws -> [SavedLayout] {
        try change { $0.filter { $0.name != layout.name } + [layout] }
    }

    public func delete(_ name: String) throws -> [SavedLayout] {
        try change { $0.filter { $0.name != name } }
    }

    private func change(_ edit: ([SavedLayout]) -> [SavedLayout]) throws -> [SavedLayout] {
        let layouts = edit(try load()).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        try file.save(layouts)
        return layouts
    }
}
