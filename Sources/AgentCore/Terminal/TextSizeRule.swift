/// The size of the terminal text, in points.
public enum TextSizeRule {
    public static let normal = 13
    public static let allowed = 9 ... 32

    /// A missing or unreadable size becomes the normal one. Any other stays inside the range.
    public static func valid(_ size: Int?) -> Int {
        guard let size else { return normal }
        return min(max(size, allowed.lowerBound), allowed.upperBound)
    }
}
