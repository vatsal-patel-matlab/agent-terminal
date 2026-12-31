import AgentCore
import SwiftUI

/// Your words, what the agent did for them, and its answer.
struct TurnView: View {
    let turn: DeskTurn
    @State private var isOpen = false
    @State private var showsWholePrompt = false

    private static let promptLines = 8
    private static let longPrompt = 500

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(turn.timeText)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Color(Theme.mutedText))
                .padding(.top, 3)
                .frame(width: DashboardLook.timeWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                prompt
                if !turn.steps.isEmpty { work }
                if let line = turn.stateLine {
                    Text(line.text)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(line.isFailure ? Theme.statusFailed : Theme.mutedText))
                        .lineLimit(2)
                }
                if let reply = turn.reply { ReplyView(text: reply) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var prompt: some View {
        if let text = turn.prompt {
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .lineSpacing(3)
                .foregroundStyle(Color(DashboardLook.bright))
                .lineLimit(showsWholePrompt ? nil : Self.promptLines)
                .textSelection(.enabled)
                .accessibilityLabel("You: \(text)")
            if text.count > Self.longPrompt || text.filter(\.isNewline).count >= Self.promptLines {
                Button(showsWholePrompt ? "Show less" : "Show all") { showsWholePrompt.toggle() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(Theme.accent))
            }
        }
    }

    private var work: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isOpen.toggle() } label: {
                HStack(spacing: 10) {
                    WorkStrip(kinds: turn.bars)
                    Text(turn.workText)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(Color(Theme.mutedText))
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color(Theme.mutedText))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Shows every step")
            .accessibilityLabel("\(turn.workText), \(isOpen ? "open" : "closed")")
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(turn.steps) { StepView(step: $0) }
                }
            }
        }
    }
}

/// One bar for each step of a turn, in the language of the pulse.
private struct WorkStrip: View {
    let kinds: [PulseSlot]

    private static let bar: CGFloat = 3
    private static let gap: CGFloat = 2
    private static let limit = 56

    var body: some View {
        let shown = Array(kinds.suffix(Self.limit))
        Canvas { context, size in
            for (index, kind) in shown.enumerated() {
                PulseView.drawBar(
                    kind, in: context, x: CGFloat(index) * (Self.bar + Self.gap), width: Self.bar, height: size.height
                )
            }
        }
        .frame(width: CGFloat(shown.count) * (Self.bar + Self.gap), height: PulseView.height)
    }
}

private struct StepView: View {
    let step: DeskStep
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step.children.isEmpty {
                line(step)
            } else {
                Button { isOpen.toggle() } label: { line(step).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint(isOpen ? "Hides the steps" : "Shows the steps")
                if isOpen {
                    ForEach(step.children) { line($0).padding(.leading, 14) }
                }
            }
        }
    }

    private func line(_ item: DeskStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Canvas { context, size in
                PulseView.drawBar(item.kind, in: context, x: 1, width: 3, height: size.height)
            }
            .frame(width: 5, height: PulseView.height)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(item.text)
                .foregroundStyle(Color(DashboardLook.codeText))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.duration)
                .monospacedDigit()
                .foregroundStyle(Color(Theme.mutedText))
        }
        .font(.system(size: 12))
        .padding(.vertical, 3)
        .padding(.leading, CGFloat(item.indent) * 14)
        .accessibilityElement(children: .combine)
    }
}
