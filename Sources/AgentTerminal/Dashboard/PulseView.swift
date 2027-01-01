import AppKit
import SwiftUI

/// One Canvas of 40 bars. Height and colour both say what happened in each 30 seconds.
struct PulseView: View {
    static let slotCount = 40
    static let gap: CGFloat = 1.5
    static let height: CGFloat = 18
    static var dim: NSColor { Theme.ink.withAlphaComponent(0.22) }
    static var read: NSColor { Theme.ink.withAlphaComponent(0.42) }

    let slots: [PulseSlot]
    var live = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SwiftUI.TimelineView(.animation(minimumInterval: 1 / 20, paused: !live || reduceMotion || !Motion.isAllowed)) { timeline in
            Canvas { context, size in
                draw(in: &context, size: size, date: timeline.date)
            }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .help(spoken)
    }

    private var filled: [PulseSlot] {
        if slots.count >= Self.slotCount { return Array(slots.suffix(Self.slotCount)) }
        return Array(repeating: .nothing, count: Self.slotCount - slots.count) + slots
    }

    private var spoken: String {
        let last = filled.last ?? .nothing
        return "Activity of the last 20 minutes, now \(Self.words(last))"
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, date: Date) {
        let count = CGFloat(Self.slotCount)
        let barWidth = max(1, (size.width - Self.gap * (count - 1)) / count)
        let newestOpacity = newestOpacity(at: date)
        for (index, slot) in filled.enumerated() {
            var drawn = context
            if index == filled.count - 1 { drawn.opacity = newestOpacity }
            Self.drawBar(slot, in: drawn, x: CGFloat(index) * (barWidth + Self.gap), width: barWidth, height: size.height)
        }
    }

    /// The one drawing of a bar, for the pulse and for the steps of a turn.
    static func drawBar(_ slot: PulseSlot, in context: GraphicsContext, x: CGFloat, width: CGFloat, height: CGFloat) {
        let look = look(slot)
        let barHeight = min(look.height, height)
        let rect = CGRect(x: x, y: (height - barHeight) / 2, width: width, height: barHeight)
        let path = Path(roundedRect: rect, cornerRadius: 2)
        if look.hollow {
            context.stroke(path, with: .color(Color(look.color)), lineWidth: 1)
        } else {
            context.fill(path, with: .color(Color(look.color)))
        }
    }

    private func newestOpacity(at date: Date) -> Double {
        guard live, !reduceMotion, Motion.isAllowed else { return 1 }
        let cycle = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
        let wave = 0.5 - 0.5 * cos(cycle * 2 * Double.pi)
        return 1 - 0.65 * wave
    }

    static func look(_ slot: PulseSlot) -> (height: CGFloat, color: NSColor, hollow: Bool) {
        switch slot {
        case .nothing:
            return (3, dim, false)
        case .read:
            return (7, read, false)
        case .run:
            return (12, Theme.activityRun, false)
        case .edit:
            return (18, Theme.accentText, false)
        case .waiting:
            return (12, Theme.statusPermission, true)
        case .failed:
            return (18, Theme.statusFailed, false)
        }
    }

    static func words(_ slot: PulseSlot) -> String {
        switch slot {
        case .nothing: return "nothing"
            case .read: return "reading"
        case .run: return "running"
        case .edit: return "editing"
        case .waiting: return "waiting for you"
        case .failed: return "failed"
        }
    }
}
