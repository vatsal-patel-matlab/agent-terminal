import Foundation

/// The short name of a project folder, also when two projects share it.
public enum ProjectName {
    public static func shown(_ path: String, among known: [String]) -> String {
        let name = (path as NSString).lastPathComponent
        let isShared = known.contains { $0 != path && ($0 as NSString).lastPathComponent == name }
        guard isShared else { return name }
        let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return "\(parent)/\(name)"
    }
}
