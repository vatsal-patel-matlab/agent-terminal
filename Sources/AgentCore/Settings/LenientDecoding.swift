import Foundation

/// Settings are edited by hand. One bad field falls back to its default and the rest still counts.
extension KeyedDecodingContainer {
    func lenient<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }

    /// Leaves out the entries that cannot be read.
    func lenientList<T: Decodable>(_ key: Key) -> [T] {
        lenient(key, [Readable<T>]()).compactMap(\.value)
    }
}

private struct Readable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}
