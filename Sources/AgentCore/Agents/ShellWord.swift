import Foundation

/// Reads one word the way a shell does: quotes, `~` and plain variables. Nothing is ever run.
enum ShellWord {
    /// The word at the start of `text`. Nil when only the shell itself could tell its value, such as `$(...)` or `$1`.
    static func read(_ text: Substring, variables: [String: String]) -> (word: String, rest: Substring)? {
        var rest = text
        var word = ""
        var quote: Character?
        if rest.first == "~" {
            let next = rest.dropFirst().first
            guard next == nil || next == "/" || next.map(endsWord) == true, let home = variables["HOME"] else { return nil }
            word = home
            rest = rest.dropFirst()
        }
        while let character = rest.first {
            if quote == nil, endsWord(character) { break }
            rest = rest.dropFirst()
            switch (character, quote) {
            case ("'", "'"), ("\"", "\""): quote = nil
            case ("'", nil), ("\"", nil): quote = character
            case ("\\", nil), ("\\", "\""):
                guard let next = rest.first else { return nil }
                // Between double quotes a backslash counts only before these.
                if quote != nil, !"\"\\$`".contains(next) { word.append(character) }
                word.append(next)
                rest = rest.dropFirst()
            case ("`", nil), ("`", "\""): return nil
            case ("$", nil), ("$", "\""):
                guard let (value, after) = variable(rest, variables: variables) else { return nil }
                word += value
                rest = after
            default: word.append(character)
            }
        }
        return quote == nil ? (word, rest) : nil
    }

    /// Quotes and backslashes go outside the quotes, because fish reads them differently inside.
    static func quoted(_ text: String) -> String {
        // Not by character: an accent after a quote would hide the quote.
        "'" + text.unicodeScalars.map { $0 == "'" || $0 == "\\" ? "'\\\($0)'" : String($0) }.joined() + "'"
    }

    private static func endsWord(_ character: Character) -> Bool {
        character.isWhitespace || ";&|()<>".contains(character)
    }

    /// `text` starts after the dollar sign.
    private static func variable(_ text: Substring, variables: [String: String]) -> (String, Substring)? {
        let hasBraces = text.first == "{"
        let start = hasBraces ? text.dropFirst() : text
        let name = start.prefix { $0 == "_" || ($0.isASCII && ($0.isLetter || $0.isNumber)) }
        var after = start.dropFirst(name.count)
        if hasBraces {
            guard after.first == "}" else { return nil }
            after = after.dropFirst()
        }
        guard let value = variables[String(name)] else { return nil }
        return (value, after)
    }
}
