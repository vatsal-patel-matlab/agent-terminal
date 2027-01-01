import Foundation

/// What the command palette knows about one entry to find it.
public struct PaletteItem: Equatable, Sendable {
    /// Stays the same between two openings, so that the entry can be remembered.
    public let key: String
    public let title: String
    public let path: String
    /// Other words that find the entry. They are not shown.
    public let keywords: [String]

    public init(key: String, title: String, path: String, keywords: [String] = []) {
        self.key = key
        self.title = title
        self.path = path
        self.keywords = keywords
    }
}

/// Finds entries even with letters missing, the best first.
public enum PaletteSearch {
    public static let recentLimit = 20

    private static let firstLetterScore = 12
    private static let wordStartScore = 8
    /// More than a word start, so the beginning of one word wins from the first letters of many.
    private static let nextLetterScore = 9
    private static let otherLetterScore = 1
    private static let keywordPenalty = 10
    private static let pathPenalty = 20

    /// Places in `items`. Equal scores, and an empty search, put recent entries first and then keep the order.
    public static func ranked(_ items: [PaletteItem], query: String, recent: [String]) -> [Int] {
        let words = folded(query).split(whereSeparator: \.isWhitespace).map(Array.init)
        let found = items.indices.compactMap { index in
            score(words, in: items[index]).map { total in
                (index: index, score: total, age: recent.firstIndex(of: items[index].key) ?? recent.count)
            }
        }
        return found.sorted { ($1.score, $0.age, $0.index) < ($0.score, $1.age, $1.index) }.map(\.index)
    }

    /// The newest first, each one once.
    public static func remembering(_ key: String, in recent: [String]) -> [String] {
        Array(([key] + recent.filter { $0 != key }).prefix(recentLimit))
    }

    /// Every word must be found, in any order. Nil when one is not.
    private static func score(_ words: [[Character]], in item: PaletteItem) -> Int? {
        let texts: [(text: [Character], penalty: Int)] = [(Array(folded(item.title)), 0)]
            + item.keywords.map { (Array(folded($0)), keywordPenalty) }
            + [(Array(folded(item.path)), pathPenalty)]
        var total = 0
        for word in words {
            let scores = texts.compactMap { entry in score(word, in: entry.text).map { $0 - entry.penalty } }
            guard let best = scores.max() else { return nil }
            total += best
        }
        return total
    }

    /// The best way to find the letters of `word` in `text`, in order.
    private static func score(_ word: [Character], in text: [Character]) -> Int? {
        guard !word.isEmpty, word.count <= text.count else { return nil }
        // For each place in the text: the best score when the last letter so far is exactly there.
        var endingAt: [Int?] = []
        for (position, letter) in word.enumerated() {
            var next = [Int?](repeating: nil, count: text.count)
            var bestBefore: Int? = position == 0 ? 0 : nil
            for index in text.indices {
                let adjacent = index > 0 && position > 0 ? endingAt[index - 1] : nil
                if text[index] == letter {
                    let jumped = bestBefore.map { $0 + placeScore(index, in: text) }
                    next[index] = [jumped, adjacent.map { $0 + nextLetterScore }].compactMap { $0 }.max()
                }
                // From the next place on, the letter before may be here.
                if position > 0 { bestBefore = [bestBefore, endingAt[index]].compactMap { $0 }.max() }
            }
            endingAt = next
        }
        return endingAt.compactMap { $0 }.max()
    }

    private static func placeScore(_ index: Int, in text: [Character]) -> Int {
        if index == 0 { return firstLetterScore }
        let before = text[index - 1]
        return before.isLetter || before.isNumber ? otherLetterScore : wordStartScore
    }

    /// Without capitals and accents.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
