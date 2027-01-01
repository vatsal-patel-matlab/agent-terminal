import Foundation

/// Takes the words out of a chat file. Claude does not promise this format, so every line that is unknown, broken or
/// cut off is skipped.
struct ClaudeChatReader {
    /// Of the text of one chat. What comes later in a longer chat is not found.
    static let textLimit = 1024 * 1024
    static let titleLimit = 80

    private static let interrupted = "[Request interrupted"
    /// Most of a file is in lines of other kinds. Decoding them all would take minutes.
    private static let typeStart = Array(#"{"type":""#.utf8)
    private static let wantedTypes = ["user", "assistant", "ai-title", "relocated"].map { Array("\"type\":\"\($0)\"".utf8) }
    private static let textBlock = Array(#""type":"text""#.utf8)
    private static let toolResult = Array(#""type":"tool_result""#.utf8)
    private static let answerLine = Array(#""type":"assistant""#.utf8)

    private var aiTitle: String?
    private var folder: String?
    private var newFolder: String?
    private var timestamp: String?
    private var messages: [ClaudeChat.Text] = []
    private var textCount = 0

    /// Nil when it is not a chat, or when the user wrote nothing in it.
    static func read(_ file: ClaudeChatFile) -> ClaudeChat? {
        var reader = ClaudeChatReader()
        do {
            try ChatLines.read(file.url) { reader.add($0) }
        } catch {
            Log.app.error("chat not read session=\(file.session.uuidString.prefix(4), privacy: .public) code=\((error as NSError).code, privacy: .public)")
            return nil
        }
        return reader.chat(of: file)
    }

    private func chat(of file: ClaudeChatFile) -> ClaudeChat? {
        guard let prompt = messages.first(where: \.isOwn), let folder = newFolder ?? folder else { return nil }
        let date = timestamp.flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        return ClaudeChat(
            file: file, folder: folder, date: date ?? file.changed,
            title: String((aiTitle ?? prompt.shown).prefix(Self.titleLimit)), messages: messages
        )
    }

    private mutating func add(_ line: UnsafeRawBufferPointer) {
        guard Self.mayMatter(line),
              let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any]
        else { return }
        switch object["type"] as? String {
        case "ai-title": aiTitle = Self.text(object["aiTitle"]) ?? aiTitle
        case "relocated": newFolder = Self.path(object["relocatedCwd"]) ?? newFolder
        case "user": addMessage(object, isOwn: true)
        case "assistant": addMessage(object, isOwn: false)
        default: break
        }
    }

    /// Only looks at the bytes. True can be wrong, and then decoding finds out.
    private static func mayMatter(_ line: UnsafeRawBufferPointer) -> Bool {
        if line.starts(with: typeStart) {
            let type = UnsafeRawBufferPointer(rebasing: line.dropFirst())
            guard wantedTypes.contains(where: { type.starts(with: $0) }) else { return false }
        }
        if line.containsBytes(textBlock) { return true }
        // Without a text block, only a prompt that is one string, a title or a folder is left.
        return !line.containsBytes(toolResult) && !line.containsBytes(answerLine)
            && wantedTypes.contains { line.containsBytes($0) }
    }

    private mutating func addMessage(_ object: [String: Any], isOwn: Bool) {
        // The summary of a long chat is written by Claude in the name of the user.
        let isHidden = ["isMeta", "isSidechain", "isCompactSummary"].contains { object[$0] as? Bool == true }
        guard !isHidden, let message = object["message"] as? [String: Any] else { return }
        folder = folder ?? Self.path(object["cwd"])
        timestamp = object["timestamp"] as? String ?? timestamp
        for text in Self.texts(in: message["content"]) where textCount < Self.textLimit {
            let words = isOwn ? Self.withoutWrappers(text) : text
            let message = ClaudeChat.Text(String(words.prefix(Self.textLimit - textCount)), isOwn: isOwn)
            guard !message.shown.isEmpty, !(isOwn && message.shown.hasPrefix(Self.interrupted)) else { continue }
            textCount += message.shown.utf8.count
            messages.append(message)
        }
    }

    private static func texts(in content: Any?) -> [String] {
        if let text = content as? String { return [text] }
        let blocks = content as? [Any] ?? []
        return blocks.compactMap { $0 as? [String: Any] }.filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
    }

    /// Commands and reminders come before the user's words, in tags like `<system-reminder>`. All their names have a hyphen.
    private static func withoutWrappers(_ text: String) -> String {
        var rest = text.drop(while: \.isWhitespace)
        while rest.first == "<" {
            let name = rest.dropFirst().prefix { $0.isLetter || $0 == "-" }
            guard name.contains("-"), let end = rest.range(of: "</\(name)>") else { break }
            rest = rest[end.upperBound...].drop(while: \.isWhitespace)
        }
        return String(rest)
    }

    private static func text(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.contains { !$0.isWhitespace } ? $0 : nil }
    }

    private static func path(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.hasPrefix("/") ? $0 : nil }
    }
}

/// Reads a file line by line, without the whole file in memory.
enum ChatLines {
    /// Longer lines hold images and the output of tools.
    static let lineLimit = 8 * 1024 * 1024
    private static let pieceSize = 1024 * 1024
    private static let newLine: Int32 = 10

    /// The bytes are only there during the call.
    static func read(_ url: URL, line: (UnsafeRawBufferPointer) -> Void) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var rest: [UInt8] = []
        var isTooLong = false
        var isAtEnd = false
        while !isAtEnd {
            try autoreleasepool {
                let piece = try handle.read(upToCount: pieceSize) ?? Data()
                isAtEnd = piece.isEmpty
                rest.append(contentsOf: piece)
                let used = rest.withUnsafeBytes { bytes in
                    complete(bytes) { found in
                        if !isTooLong { line(found) }
                        isTooLong = false
                    }
                }
                rest.removeFirst(used)
                if rest.count > lineLimit {
                    rest.removeAll()
                    isTooLong = true
                }
            }
        }
        // The last line has no end while Claude is still writing it.
        if !isTooLong { rest.withUnsafeBytes(line) }
    }

    /// Calls `line` for each line that has an end. Returns how many bytes that were.
    private static func complete(_ bytes: UnsafeRawBufferPointer, line: (UnsafeRawBufferPointer) -> Void) -> Int {
        guard let base = bytes.baseAddress else { return 0 }
        var start = 0
        while start < bytes.count, let end = memchr(base + start, newLine, bytes.count - start) {
            let length = UnsafeRawPointer(end) - (base + start)
            line(UnsafeRawBufferPointer(start: base + start, count: length))
            start += length + 1
        }
        return start
    }
}
