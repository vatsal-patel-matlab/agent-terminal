import Foundation

/// Something in the terminal that may be a file, such as `Sources/Foo.swift:42`. Only the disk can tell.
public struct PathInText: Equatable, Sendable {
    public let path: String
    public let line: Int?
    public let column: Int?

    private static let opening = Set("\"'`“‘([{<")
    private static let closing = Set("\"'`”’)]}>.,;:!?…")
    private static let tableLines = Set("│┃║")
    private static let quotes: [(open: Character, close: Character)] = [
        ("\"", "\""), ("'", "'"), ("`", "`"), ("“", "”"), ("‘", "’"),
    ]
    /// These end a path in `Update(a.swift)`, `--file=a.swift` and `@a.swift`, but also occur in real names.
    private static let separators = Set("\"'`“”‘’()[]{}<>,;|=@")

    /// Nil when nothing is left without the quotes, brackets and punctuation around it.
    public init?(_ text: String) {
        var text = text[...]
        while let first = text.first, first.isWhitespace || Self.opening.contains(first) { text.removeFirst() }
        while let last = text.last, last.isWhitespace || Self.closing.contains(last) { text.removeLast() }
        guard !text.isEmpty, !text.contains("://") else { return nil }
        // `:42`, `:42:7` and `:42-50`. Search tools also put the found text right after it.
        guard let match = text.wholeMatch(of: #/([^:]+):(\d+)(?:-\d+)?(?::(\d+))?(?::.*)?/#) else {
            path = String(text)
            line = nil
            column = nil
            return
        }
        path = String(match.1)
        line = Int(match.2)
        column = match.3.flatMap { Int($0) }
    }

    /// What the character at `index` may belong to, the longest first, because names can contain spaces and brackets.
    public static func candidates(in text: String, at index: Int) -> [PathInText] {
        let characters = Array(text)
        guard characters.indices.contains(index), !characters[index].isWhitespace else { return [] }
        let words = quoted(in: characters, around: index) + [
            word(in: characters, around: index) { $0.isWhitespace || tableLines.contains($0) },
            word(in: characters, around: index) {
                $0.isWhitespace || tableLines.contains($0) || separators.contains($0)
            },
        ]
        return words.compactMap(PathInText.init)
    }

    private static func quoted(in characters: [Character], around index: Int) -> [String] {
        quotes.compactMap { quote in
            guard let start = characters[..<index].lastIndex(of: quote.open),
                  let end = characters[index...].firstIndex(of: quote.close)
            else { return nil }
            return String(characters[(start + 1)..<end])
        }
    }

    private static func word(
        in characters: [Character], around index: Int, endsAt isEnd: (Character) -> Bool
    ) -> String {
        guard !isEnd(characters[index]) else { return "" }
        let start = characters[..<index].lastIndex(where: isEnd).map { $0 + 1 } ?? 0
        let end = characters[index...].firstIndex(where: isEnd) ?? characters.count
        return String(characters[start..<end])
    }
}

/// Where a clicked link goes. Everything that names a file takes the careful way.
public enum TerminalLink: Equatable {
    case web
    /// Empty when the file is on another computer.
    case file([PathInText])

    public init(_ link: String, thisHost: String) {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased() else {
            self = .file([PathInText(link)].compactMap { $0 })
            return
        }
        guard scheme == "file" else {
            self = .web
            return
        }
        let host = (url.host ?? "").lowercased()
        let isHere = ["", "localhost", thisHost.lowercased()].contains(host)
        self = .file(isHere ? [PathInText(url.path)].compactMap { $0 } : [])
    }
}
