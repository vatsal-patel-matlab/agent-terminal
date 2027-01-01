import Foundation

/// What the user typed in a search field. Every word must be somewhere, in any order.
public struct SearchWords: Equatable, Sendable {
    private let words: [String]

    public init(_ text: String) {
        words = text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Without words, everything matches. Capitals and accents do not count.
    public func match(_ texts: [String]) -> Bool {
        words.allSatisfy { word in
            texts.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}
