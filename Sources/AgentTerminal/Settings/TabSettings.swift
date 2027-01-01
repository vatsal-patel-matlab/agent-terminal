import Foundation

@MainActor
final class TabSettings: ObservableObject {
    private static let reopensKey = "tabsReopen"
    private static let resumesClaudeKey = "tabsResumeClaude"

    /// On until the user turns it off.
    @Published var reopens: Bool { didSet { defaults.set(reopens, forKey: Self.reopensKey) } }
    /// Off until the user turns it on.
    @Published var resumesClaude: Bool { didSet { defaults.set(resumesClaude, forKey: Self.resumesClaudeKey) } }
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        reopens = defaults.object(forKey: Self.reopensKey) as? Bool ?? true
        resumesClaude = defaults.bool(forKey: Self.resumesClaudeKey)
    }
}
