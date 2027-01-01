import Foundation

/// The old chats of all accounts. Only reads Claude's files, and keeps their text in memory and never on the disk.
public actor ClaudeChatLibrary {
    /// Of all the text in memory, counted with its second copy for the search. The oldest chats are left out first.
    private static let memoryLimit = 128 * 1024 * 1024
    private static let filesAtOnce = 4

    private struct Entry {
        let file: ClaudeChatFile
        /// Nil for a file without a chat, so that it is not read again.
        let chat: ClaudeChat?
    }

    private var entries: [URL: Entry] = [:]
    public private(set) var isLoading = false

    public init() {}

    /// Reads new and changed chats in the background, the newest first. Meanwhile a search finds what is there.
    public func refresh(accountFolders: [String]) {
        guard !isLoading else { return }
        isLoading = true
        Task.detached(priority: .utility) { await self.load(Self.files(in: accountFolders)) }
    }

    public func search(_ query: String) -> [ClaudeChatMatch] {
        ClaudeChatSearch.matches(in: entries.values.compactMap(\.chat), query: query)
    }

    private func load(_ files: [ClaudeChatFile]) async {
        let start = Date()
        var waiting = files[...]
        var kept: Set<URL> = []
        var used = 0
        await withTaskGroup(of: Entry.self) { group in
            var running = 0
            while true {
                while running < Self.filesAtOnce, used < Self.memoryLimit, let file = waiting.popFirst() {
                    kept.insert(file.url)
                    if let known = entries[file.url], known.file == file {
                        used += known.chat?.byteCount ?? 0
                        continue
                    }
                    running += 1
                    group.addTask(priority: .utility) { Entry(file: file, chat: ClaudeChatReader.read(file)) }
                }
                guard let entry = await group.next() else { break }
                running -= 1
                used += entry.chat?.byteCount ?? 0
                entries[entry.file.url] = entry
            }
        }
        entries = entries.filter { kept.contains($0.key) }
        isLoading = false
        let seconds = Date().timeIntervalSince(start)
        Log.app.info("chats read files=\(files.count, privacy: .public) bytes=\(used, privacy: .public) seconds=\(seconds, privacy: .public)")
    }

    /// Newest first. A chat that is in two project folders counts once.
    static func files(in accountFolders: [String]) -> [ClaudeChatFile] {
        var places: Set<String> = []
        let found = accountFolders.flatMap { account -> [ClaudeChatFile] in
            // Two accounts can share their chats with a link.
            let projects = URL(fileURLWithPath: account + "/projects").resolvingSymlinksInPath()
            guard places.insert(projects.path).inserted else { return [] }
            return contents(of: projects).flatMap(contents).compactMap { file($0, accountFolder: account) }
        }
        var seen: Set<String> = []
        return found.sorted { $0.changed > $1.changed }.filter { seen.insert($0.accountFolder + $0.session.uuidString).inserted }
    }

    /// Nothing for a folder that is missing or may not be read.
    private static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(fileKeys))) ?? []
    }

    private static let fileKeys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]

    private static func file(_ url: URL, accountFolder: String) -> ClaudeChatFile? {
        guard url.pathExtension == "jsonl", let session = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
              let values = try? url.resourceValues(forKeys: fileKeys), values.isRegularFile == true,
              let size = values.fileSize, let changed = values.contentModificationDate
        else { return nil }
        return ClaudeChatFile(url: url, session: session, accountFolder: accountFolder, size: size, changed: changed)
    }
}
