import AgentCore
import AppKit
import SwiftUI

struct AgentRowView: View {
    let row: DashboardRow
    let density: Density
    let actions: DashboardActions

    @State private var hovering = false

    var body: some View {
        Button {
            actions.open(row.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                StatusTile(mark: row.mark)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(Theme.text))
                            .layoutPriority(1)
                        if !density.hasTwoLineRows { nowText }
                        Spacer(minLength: 0)
                        Text(row.timeText)
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Color(Theme.mutedText))
                            .layoutPriority(2)
                            .opacity(showsClose ? 0 : 1)
                    }
                    if density.hasTwoLineRows {
                        if !now.isEmpty { nowText }
                        if !row.metaLine.isEmpty || warning != nil { place }
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, density.agentRowPadding)
            .background(background, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(fullText)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(row.selected ? [.isSelected] : [])
        .accessibilityHint("Shows its terminal. Return types in it.")
        .overlay(alignment: .topTrailing) { if showsClose { closeButton } }
        .onHover { hovering = $0 }
        .contextMenu {
            if row.pane != nil { Button(Self.closeTitle, action: close) }
        }
        .accessibilityActions {
            if row.pane != nil { Button(Self.closeTitle, action: close) }
        }
    }

    private static let closeTitle = "Close Agent…"

    /// In the place of the time, so nothing moves under the mouse.
    private var showsClose: Bool { hovering && row.pane != nil }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color(Theme.text))
                .frame(width: 20, height: 20)
                .hoverFace()
        }
        .buttonStyle(.plain)
        .help("Close this agent. Asks first.")
        .accessibilityHidden(true)
        .padding(.trailing, 6)
        .padding(.top, max(0, density.agentRowPadding - 2))
    }

    private func close() {
        if let pane = row.pane { actions.closeAgent(pane) }
    }

    /// A row cuts long lines, so the tooltip has them whole.
    private var fullText: String { [row.name, now, row.project].filter { !$0.isEmpty }.joined(separator: "\n") }

    private var nowText: some View {
        Text(now).font(.system(size: 12)).foregroundStyle(nowColor)
    }

    private var place: some View {
        HStack(spacing: 8) {
            Text(row.metaLine).foregroundStyle(Color(Theme.mutedText))
            Spacer(minLength: 0)
            if let warning { ContextLabel(context: warning) }
        }
        .font(.system(size: 11))
    }

    /// The number is at the top of its page. In the list it is only news when it is nearly full.
    private var warning: ContextUsage? { row.context.flatMap { $0.isNearlyFull ? $0 : nil } }

    /// A question stays visible in a long list, also when another row is chosen.
    private var needsAnswer: Bool { row.nowTone == .permission && row.pane != nil }

    private var border: Color {
        if needsAnswer { return Color(Theme.statusPermission).opacity(row.selected ? 0.6 : 0.3) }
        // Green like the tick. Blue means working.
        if row.isFinished { return Color(Theme.statusDone).opacity(row.selected ? 0.6 : 0.3) }
        return row.selected ? Color(Theme.hairline) : .clear
    }

    private var background: Color {
        if row.selected { return Color(Theme.selection) }
        return hovering ? Color(Theme.hover) : .clear
    }

    /// What it does now. A stopped one is under "Stopped" already, so only its place is news.
    private var now: String { row.mark == .stopped ? "" : row.waitLine ?? row.nowLine }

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
final class StatusMarkNSView: NSView, Themed {
    var mark: DashboardMark = .later {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false }

    func applyTheme() { needsDisplay = true }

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
