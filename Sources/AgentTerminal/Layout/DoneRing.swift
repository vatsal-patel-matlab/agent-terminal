import AgentCore
import AppKit

/// The ring around a pane or tab whose agent finished. It stays until you look at the pane.
@MainActor
enum DoneRing {
    static func update(_ layer: CALayer?, status: AgentStatus, width: CGFloat, otherwise border: (color: NSColor, width: CGFloat)) {
        let isDone = status == .done
        layer?.borderColor = (isDone ? Theme.statusDone : border.color).cgColor
        layer?.borderWidth = isDone ? width : border.width
        if !isDone {
            layer?.removeAnimation(forKey: pulseKey)
        }
    }

    /// Three slow flashes at the moment the agent finishes.
    static func pulse(_ layer: CALayer?) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let pulse = CABasicAnimation(keyPath: "borderColor")
        pulse.fromValue = Theme.statusDone.cgColor
        pulse.toValue = Theme.statusDone.withAlphaComponent(0.15).cgColor
        pulse.duration = 0.4
        pulse.autoreverses = true
        pulse.repeatCount = 3
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(pulse, forKey: pulseKey)
    }

    private static let pulseKey = "doneRing"
}
