import Foundation

/// Finds chats by their words, in any order, without looking at capitals and accents.
public enum ClaudeChatSearch {
    static let limit = 50
    private static let snippetBefore = 40
    private static let snippetLength = 160

    /// From the best to the weakest.
    private enum Rank: Int {
        case scattered, scatteredInOwnText, phrase, phraseInOwnText
    }

    /// An empty search gives the newest chats. Gives up with nothing when the task is cancelled.
    public static func matches(in chats: [ClaudeChat], query: String) -> [ClaudeChatMatch] {
        let words = PaletteSearch.folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
        let phrase = words.joined(separator: " ")
        var found: [(chat: ClaudeChat, rank: Int)] = []
        for chat in chats {
            if Task.isCancelled { return [] }
            if words.isEmpty {
                found.append((chat, 0))
            } else if let rank = rank(of: chat, phrase: Array(phrase.utf8), words: words.map { Array($0.utf8) }) {
                found.append((chat, rank.rawValue))
            }
        }
        let best = found.sorted { ($0.rank, $0.chat.date) > ($1.rank, $1.chat.date) }.prefix(limit)
        // One long word says more about a place than a short one.
        let needles = [phrase] + words.sorted { $0.count > $1.count }
        return best.map { match($0.chat, needles: needles) }
    }

    private static func rank(of chat: ClaudeChat, phrase: [UInt8], words: [[UInt8]]) -> Rank? {
        let texts = [chat.title] + chat.messages
        let own = texts.filter(\.isOwn)
        func occurs(_ needle: [UInt8], in texts: [ClaudeChat.Text]) -> Bool {
            texts.contains { $0.folded.containsBytes(needle) }
        }
        if occurs(phrase, in: own) { return .phraseInOwnText }
        if occurs(phrase, in: texts) { return .phrase }
        // One word is the whole phrase.
        guard words.count > 1, words.allSatisfy({ occurs($0, in: texts) }) else { return nil }
        return words.allSatisfy { occurs($0, in: own) } ? .scatteredInOwnText : .scattered
    }

    private static func match(_ chat: ClaudeChat, needles: [String]) -> ClaudeChatMatch {
        ClaudeChatMatch(
            session: chat.session, accountFolder: chat.accountFolder, folder: chat.folder, date: chat.date,
            title: chat.title.shown, snippet: snippet(of: chat, needles: needles)
        )
    }

    /// Around the first needle that a message has, the user's own messages first.
    private static func snippet(of chat: ClaudeChat, needles: [String]) -> String {
        for needle in needles where !needle.isEmpty {
            let bytes = Array(needle.utf8)
            let places = chat.messages.filter { $0.folded.containsBytes(bytes) }
            if let place = places.first(where: \.isOwn) ?? places.first {
                return snippet(of: place.shown, around: needle)
            }
        }
        return chat.messages.first.map { snippet(of: $0.shown, around: "") } ?? ""
    }

    private static func snippet(of text: String, around needle: String) -> String {
        let found = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive])?.lowerBound ?? text.startIndex
        let start = text.index(found, offsetBy: -snippetBefore, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(start, offsetBy: snippetLength, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
    }
}

extension Array where Element == UInt8 {
    func containsBytes(_ needle: [UInt8]) -> Bool {
        withUnsafeBytes { $0.containsBytes(needle) }
    }
}

extension UnsafeRawBufferPointer {
    func containsBytes(_ needle: [UInt8]) -> Bool {
        guard let baseAddress, !needle.isEmpty else { return needle.isEmpty }
        return memmem(baseAddress, count, needle, needle.count) != nil
    }
}
