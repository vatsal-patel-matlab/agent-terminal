import Foundation

/// On until the user turns it off.
@MainActor
final class TabSettings: ObservableObject {
    private static let reopensKey = "tabsReopen"

    @Published var reopens: Bool { didSet { defaults.set(reopens, forKey: Self.reopensKey) } }
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        reopens = defaults.object(forKey: Self.reopensKey) as? Bool ?? true
    }
}
