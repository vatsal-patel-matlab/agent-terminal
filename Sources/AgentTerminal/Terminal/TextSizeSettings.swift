import AgentCore
import SwiftUI

/// One text size for all terminals.
@MainActor
final class TextSizeSettings: ObservableObject {
    private static let key = "terminalTextSize"

    @Published private(set) var points: Int
    var onChange: () -> Void = {}
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        points = TextSizeRule.valid(defaults.object(forKey: Self.key) as? Int)
    }

    func makeBigger() { set(points + 1) }
    func makeSmaller() { set(points - 1) }
    func makeNormal() { set(TextSizeRule.normal) }

    func set(_ size: Int) {
        let size = TextSizeRule.valid(size)
        guard size != points else { return }
        points = size
        defaults.set(size, forKey: Self.key)
        Log.settings.info("terminal text size=\(size, privacy: .public)")
        onChange()
    }
}

/// The part of the settings window for the terminals.
struct TextSizeSection: View {
    @ObservedObject var textSize: TextSizeSettings

    var body: some View {
        Section("Terminal") {
            Stepper(value: Binding(get: { textSize.points }, set: textSize.set), in: TextSizeRule.allowed) {
                Text("Text size: \(textSize.points) points")
                Text("For all terminals. The View menu can also change it, and the size in one terminal.")
            }
            Button("Normal Text Size", action: textSize.makeNormal)
                .disabled(textSize.points == TextSizeRule.normal)
        }
    }
}
