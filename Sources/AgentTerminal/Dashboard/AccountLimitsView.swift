import AgentCore
import SwiftUI

struct AccountLimitsRow: Equatable, Identifiable {
    var id: String
    var name: String
    var limits: AccountLimits
}

/// The limits of each Claude account, under the list of agents. All agents of an account share them.
struct AccountLimitsView: View {
    let accounts: [AccountLimitsRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(accounts) { account in
                VStack(alignment: .leading, spacing: 8) {
                    Text("Limits of \(account.name)").fontWeight(.medium).foregroundStyle(Color(Theme.text))
                    if let limit = account.limits.fiveHour { LimitLine(title: "5 hours", limit: limit) }
                    if let limit = account.limits.sevenDay { LimitLine(title: "7 days", limit: limit) }
                }
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .lineLimit(1)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding([.horizontal, .top], 12)
    }
}

private struct LimitLine: View {
    let title: String
    let limit: LimitUsage

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                if limit.isNearlyFull { Image(systemName: "exclamationmark.triangle") }
                Text("\(limit.percent)% used")
                Spacer(minLength: 0)
                Text(resetText)
            }
            .foregroundStyle(Color(limit.isNearlyFull ? Theme.statusPermission : Theme.mutedText))
            bar
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(limit.percent)% used\(limit.isNearlyFull ? ", nearly full" : ""), \(resetText)")
    }

    private var bar: some View {
        GeometryReader { geo in
            Capsule().fill(Color(Theme.selectedTab))
            Capsule()
                .fill(Color(limit.isNearlyFull ? Theme.statusPermission : Theme.accentText))
                .frame(width: geo.size.width * CGFloat(min(limit.percent, 100)) / 100)
        }
        .frame(height: 4)
    }

    private var resetText: String { limit.resetText(now: Date()) }
}

/// How full the context of one agent is.
struct ContextLabel: View {
    let context: ContextUsage

    var body: some View {
        HStack(spacing: 4) {
            if context.isNearlyFull { Image(systemName: "exclamationmark.triangle") }
            Text(context.text).monospacedDigit()
        }
        .foregroundStyle(Color(context.isNearlyFull ? Theme.statusPermission : Theme.mutedText))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(context.spoken)
        .help("How full the context of this agent is")
    }
}
