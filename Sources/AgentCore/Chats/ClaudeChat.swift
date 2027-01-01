import Foundation

/// One file in which Claude keeps a chat.
public struct ClaudeChatFile: Equatable, Sendable {
    public let url: URL
    /// A real UUID and not text, because it is typed in a shell later.
    public let session: UUID
    public let accountFolder: String
    public let size: Int
    public let changed: Date

    public init(url: URL, session: UUID, accountFolder: String, size: Int, changed: Date) {
        self.url = url
        self.session = session
        self.accountFolder = accountFolder
        self.size = size
        self.changed = changed
    }
}

/// The words of an old chat. Kept in memory only.
public struct ClaudeChat: Equatable, Sendable {
    /// One title, prompt or answer on one line.
    struct Text: Equatable, Sendable {
        let shown: String
        /// Without capitals and accents, as bytes, because a search goes through all of them.
        let folded: [UInt8]
        /// The title or a prompt, and not what Claude wrote.
        let isOwn: Bool

        init(_ text: String, isOwn: Bool) {
            shown = PromptRule.cleaned(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            folded = Array(PaletteSearch.folded(shown).utf8)
            self.isOwn = isOwn
        }
    }

    public let session: UUID
    public let accountFolder: String
    public let folder: String
    public let date: Date
    let title: Text
    /// In the order of the chat.
    let messages: [Text]
    /// About what it needs in memory.
    let byteCount: Int

    init(file: ClaudeChatFile, folder: String, date: Date, title: String, messages: [Text]) {
        session = file.session
        accountFolder = file.accountFolder
        self.folder = folder
        self.date = date
        self.title = Text(title, isOwn: true)
        self.messages = messages
        byteCount = messages.reduce(0) { $0 + $1.shown.utf8.count + $1.folded.count }
    }
}

/// A chat that was found.
public struct ClaudeChatMatch: Equatable, Sendable {
    public let session: UUID
    public let accountFolder: String
    public let folder: String
    public let date: Date
    public let title: String
    /// The text around the found words, or the start of the chat.
    public let snippet: String
}
