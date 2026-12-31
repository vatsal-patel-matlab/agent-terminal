import AgentCore
import AppKit
import SwiftUI

struct AgentRowView: View {
    let row: DashboardRow
    let actions: DashboardActions

    @State private var hovering = false

    var body: some View {
        Button {
            actions.select(row.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                StatusMarkView(mark: row.mark)
                    .accessibilityHidden(true)
                    .frame(width: 14, height: 14)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(row.selected ? DashboardLook.bright : Theme.text))
                        Spacer(minLength: 0)
                        Text(row.timeText)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Color(Theme.mutedText))
                    }
                    Text(row.waitLine ?? row.nowLine)
                        .font(.system(size: 12))
                        .foregroundStyle(nowColor)
                    if row.showsPulse {
                        PulseView(slots: row.pulse, live: row.mark == .status(.working))
                            .padding(.top, 3)
                    }
                }
                .lineLimit(1)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 12)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded { actions.open(row.id) })
        .help("\(row.project). Double-click opens the tab.")
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(row.selected ? [.isSelected] : [])
        .accessibilityHint("Shows the conversation. Return writes to the agent.")
    }

    private var background: Color {
        if row.selected { return Color(nsColor: Theme.selected) }
        if hovering { return Color(nsColor: Theme.hover) }
        return .clear
    }

    private var nowColor: Color {
        switch row.nowTone {
        case .normal: return Color(nsColor: Theme.mutedText)
        case .permission: return Color(nsColor: Theme.statusPermission)
        case .failed: return Color(nsColor: Theme.statusFailed)
        case .done: return Color(nsColor: Theme.statusDone)
        }
    }

    private var spoken: String {
        var parts = [row.mark.word, row.name, row.project, row.nowLine]
        if let wait = row.waitLine { parts.append(wait) }
        if !row.timeText.isEmpty { parts.append(row.timeText) }
        return parts.joined(separator: ", ")
    }
}

/// Draws StatusMark, or three dots for a task that waits and a line for a stopped one.
struct StatusMarkView: NSViewRepresentable {
    let mark: DashboardMark

    func makeNSView(context: Context) -> StatusMarkNSView {
        StatusMarkNSView()
    }

    func updateNSView(_ view: StatusMarkNSView, context: Context) {
        view.mark = mark
    }
}

@MainActor
final class StatusMarkNSView: NSView {
    var mark: DashboardMark = .later {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        switch mark {
        case .status(let status):
            guard let drawing = StatusMark(status) else { return }
            drawing.draw(in: bounds, color: drawing.color)
            setAccessibilityLabel(status.displayText)
        case .later:
            drawBars(at: [3.5, 8, 12.5], width: 0.01)
            setAccessibilityLabel(mark.word)
        case .stopped:
            drawBars(at: [4], width: 8)
            setAccessibilityLabel(mark.word)
        }
    }

    private func drawBars(at starts: [CGFloat], width: CGFloat) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: bounds.minX, y: bounds.minY)
        context.scaleBy(x: bounds.width / StatusMark.gridSize, y: bounds.height / StatusMark.gridSize)
        context.setStrokeColor(Theme.mutedText.cgColor)
        context.setLineWidth(StatusMark.barWidth)
        context.setLineCap(.round)
        for x in starts {
            context.move(to: CGPoint(x: x, y: 8))
            context.addLine(to: CGPoint(x: x + width, y: 8))
        }
        context.strokePath()
        context.restoreGState()
    }
}
