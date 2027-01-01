import Foundation

/// Turns typed text into a web address. Only http and https are allowed, so a page never opens local files.
public enum BrowserAddress {
    private static let schemes: Set<String> = ["http", "https"]
    private static let localNames = [".local", ".localhost", ".test"]

    public static func isWeb(_ url: URL) -> Bool {
        schemes.contains(url.scheme?.lowercased() ?? "") && !(url.host ?? "").isEmpty
    }

    /// `localhost:3000` and `example.com/a` work without `http`.
    public static func url(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        if text.contains("://") {
            return URL(string: text).flatMap { isWeb($0) ? $0 : nil }
        }
        guard let parts = URLComponents(string: "http://\(text)"), let host = parts.host, !host.isEmpty,
              parts.user == nil
        else { return nil }
        let isLocal = isLocalHost(host)
        guard isLocal || host.contains(".") || parts.port != nil else { return nil }
        let scheme = isLocal || !host.contains(".") ? "http" : "https"
        return URL(string: "\(scheme)://\(text)")
    }

    /// What the address bar opens: an address, or else a web search.
    public static func urlOrSearch(from text: String) -> URL? {
        if let url = url(from: text) { return url }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !words.contains("://") else { return nil }
        var search = URLComponents(string: "https://www.google.com/search")
        search?.queryItems = [URLQueryItem(name: "q", value: words)]
        return search?.url
    }

    private static func isLocalHost(_ host: String) -> Bool {
        let host = host.lowercased()
        let isNumber = host.allSatisfy { $0.isNumber || $0 == "." }
        return host == "localhost" || host.hasPrefix("[") || host.contains(":") || isNumber
            || localNames.contains { host.hasSuffix($0) }
    }
}
