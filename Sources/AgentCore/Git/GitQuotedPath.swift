import Foundation

/// Unquotes Git C-style path names used in diffs.
enum GitQuotedPath {
    static func unquote(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\t"))
        guard trimmed.hasPrefix("\""), trimmed.hasSuffix("\""), trimmed.count >= 2 else {
            return trimmed
        }
        return unescape(String(trimmed.dropFirst().dropLast()))
    }

    static func stripSidePrefix(_ path: String) -> String {
        if path == "/dev/null" { return path }
        if path.hasPrefix("a/") || path.hasPrefix("b/") {
            return String(path.dropFirst(2))
        }
        return path
    }

    /// Reads the two paths on a `diff --git` line.
    static func diffGitPaths(_ line: String) -> (old: String, new: String)? {
        let prefix = "diff --git "
        guard line.hasPrefix(prefix) else { return nil }
        let rest = String(line.dropFirst(prefix.count))
        guard let pair = splitTwoPaths(rest) else { return nil }
        return (stripSidePrefix(unquote(pair.0)), stripSidePrefix(unquote(pair.1)))
    }

    static func headerPath(_ line: String, prefix: String) -> String? {
        guard line.hasPrefix(prefix) else { return nil }
        return stripSidePrefix(unquote(String(line.dropFirst(prefix.count))))
    }

    private static func splitTwoPaths(_ rest: String) -> (String, String)? {
        if rest.hasPrefix("\"") {
            guard let end = closingQuote(in: rest) else { return nil }
            let first = String(rest[...end])
            let after = rest[rest.index(after: end)...].drop(while: { $0 == " " })
            guard !after.isEmpty else { return nil }
            return (first, String(after))
        }
        if let range = rest.range(of: " \"b/") ?? rest.range(of: " b/") {
            let second = rest[range.lowerBound...].dropFirst()
            return (String(rest[..<range.lowerBound]), String(second))
        }
        return nil
    }

    private static func closingQuote(in text: String) -> String.Index? {
        var index = text.index(after: text.startIndex)
        var escaped = false
        while index < text.endIndex {
            let character = text[index]
            if escaped {
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "\"" {
                return index
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func unescape(_ text: String) -> String {
        // Git writes one number per byte, and a letter such as é has two bytes.
        var result: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if character != "\\" {
                result.append(contentsOf: character.utf8)
                continue
            }
            guard index < text.endIndex else {
                result.append(UInt8(ascii: "\\"))
                break
            }
            let next = text[index]
            if next >= "0", next <= "7" {
                result.append(UInt8(truncatingIfNeeded: readOctal(text, from: &index)))
            } else {
                index = text.index(after: index)
                result.append(contentsOf: escape(next).utf8)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func readOctal(_ text: String, from index: inout String.Index) -> Int {
        var value = 0
        var taken = 0
        while taken < 3, index < text.endIndex {
            let character = text[index]
            guard character >= "0", character <= "7" else { break }
            value = value * 8 + (Int(String(character)) ?? 0)
            index = text.index(after: index)
            taken += 1
        }
        return value
    }

    private static func escape(_ character: Character) -> Character {
        switch character {
        case "n": return "\n"
        case "t": return "\t"
        case "r": return "\r"
        case "\"": return "\""
        case "\\": return "\\"
        default: return character
        }
    }
}
