import AgentCore
import AppKit
import SwiftUI

struct AgentRowView: View {
    let row: DashboardRow
    let actions: DashboardActions

    @State private var hovering = false

    var body: some View {
        Button {
            actions.open(row.id)
        } label: {
            HStack(alignment: .top, spacing: 9) {
                StatusMarkIcon(mark: row.mark).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(Theme.text))
                        Spacer(minLength: 0)
                        if let context = row.context { ContextLabel(context: context).font(.system(size: 11)) }
                        Text(row.timeText)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Color(Theme.mutedText))
                    }
                    if !line.isEmpty { Text(line).font(.system(size: 12)).foregroundStyle(nowColor) }
                    if row.showsPulse {
                        PulseView(slots: row.pulse, live: row.mark == .status(.working))
                            .padding(.top, 3)
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(border, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(row.project)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(row.selected ? [.isSelected] : [])
        .accessibilityHint("Shows its terminal. Return types in it.")
    }

    /// A question stays visible in a long list, also when another row is chosen.
    private var needsAnswer: Bool { row.nowTone == .permission && row.pane != nil }

    private var border: Color {
        if needsAnswer { return Color(Theme.statusPermission).opacity(row.selected ? 0.55 : 0.3) }
        // Green like the tick. Blue means working.
        if row.isFinished { return Color(Theme.statusDone).opacity(row.selected ? 0.55 : 0.3) }
        return .clear
    }

    private var background: Color {
        if row.selected { return Color(nsColor: Theme.selection) }
        if hovering { return Color(nsColor: Theme.hover) }
        return .clear
    }

    /// A stopped one is under "Stopped" already, so only its place is news.
    private var line: String {
        let now = row.mark == .stopped ? "" : row.waitLine ?? row.nowLine
        return (needsAnswer ? [now, row.metaLine] : [row.metaLine, now]).filter { !$0.isEmpty }.joined(separator: "  ·  ")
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
        if let context = row.context { parts.append(context.spoken) }
        if !row.timeText.isEmpty { parts.append(row.timeText) }
        return parts.joined(separator: ", ")
    }
}

/// The status. Its shape says the same as its colour.
struct StatusMarkIcon: View {
    let mark: DashboardMark
    var size: CGFloat = 14

    var body: some View {
        Group {
            if mark == .worktree {
                Image(systemName: "arrow.triangle.branch").font(.system(size: size * 0.8)).foregroundStyle(Color(mark.color))
            } else {
                StatusMarkView(mark: mark)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
        case .later, .starting, .worktree:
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
