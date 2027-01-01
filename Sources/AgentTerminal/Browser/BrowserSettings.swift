import Foundation

/// Both are off until the user turns them on.
@MainActor
final class BrowserSettings: ObservableObject {
    private static let isOnKey = "browserIsOn"
    private static let claudeKey = "browserClaudeMayUse"

    @Published var isOn: Bool { didSet { save() } }
    /// Kept while the browser is off, but then it does nothing.
    @Published var allowsClaude: Bool { didSet { save() } }
    var onChange: () -> Void = {}
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Self.isOnKey)
        allowsClaude = defaults.bool(forKey: Self.claudeKey)
    }

    var claudeMayUse: Bool { isOn && allowsClaude }

    private func save() {
        defaults.set(isOn, forKey: Self.isOnKey)
        defaults.set(allowsClaude, forKey: Self.claudeKey)
        onChange()
    }
}
