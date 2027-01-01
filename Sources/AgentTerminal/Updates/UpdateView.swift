import AgentCore
import SwiftUI

/// What is new, and the buttons that install it.
struct UpdateView: View {
    private static let width: CGFloat = 400
    private static let shownWhenCurrent = 5

    @ObservedObject var updates: UpdateController
    let workingAgents: () -> Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if !shown.isEmpty {
                ScrollView { notes }.frame(height: 260)
            }
            if case .failed(let text) = updates.step {
                Label(text, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color(Theme.statusPermission))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isNewer { install }
            Hairline()
            footer
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .font(.system(size: 13))
        .foregroundStyle(Color(Theme.text))
        .background(Color(Theme.raised))
    }

    private var isNewer: Bool { !updates.newer.isEmpty }

    private var shown: [AppRelease] {
        isNewer ? updates.newer : Array(updates.releases.prefix(Self.shownWhenCurrent))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(isNewer ? "A new version is ready" : "What's new").font(.system(size: 15, weight: .medium))
            note(versions)
        }
    }

    private var versions: String {
        let current = updates.current?.description ?? "unknown"
        if let newest = updates.newer.first?.version { return "You have \(current). The newest is \(newest)." }
        return updates.releases.isEmpty ? "You have \(current)." : "You have \(current), the newest version."
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(shown, id: \.version) { release in
                VStack(alignment: .leading, spacing: 6) {
                    Text("Version \(release.version.description)").fontWeight(.medium)
                    ForEach(Array(release.notes.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("•").foregroundStyle(Color(Theme.mutedText)).accessibilityHidden(true)
                            Text(verbatim: line).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var install: some View {
        if !updates.mayReplace {
            note("This copy is not in an Applications folder, so it does not update itself.")
        } else if updates.step == .downloading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Downloading. You can keep working.")
            }
        } else if updates.installsAtQuit {
            HStack {
                Label("Goes in when you quit", systemImage: "checkmark.circle")
                Spacer()
                Button("Cancel") { updates.cancelInstallAtQuit() }.buttonStyle(DashboardButtonStyle(kind: .filled))
            }
        } else {
            note(warning)
            HStack {
                Button("Restart and Update") { run(.now) }.buttonStyle(DashboardButtonStyle(kind: .accent))
                Button("Update When I Quit") { run(.atQuit) }.buttonStyle(DashboardButtonStyle(kind: .filled))
            }
        }
    }

    private var warning: String {
        switch workingAgents() {
        case 0: return "Restarting closes all tabs."
        case 1: return "1 agent is working. Restarting closes all tabs and stops it."
        case let count: return "\(count) agents are working. Restarting closes all tabs and stops them."
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color(Theme.mutedText))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack {
            Toggle("Check automatically", isOn: $updates.isAutomatic).toggleStyle(.checkbox)
            Spacer()
            Button(updates.step == .checking ? "Checking…" : "Check Now") { Task { await updates.check(asked: true) } }
                .buttonStyle(DashboardButtonStyle(kind: .quiet, isSmall: true))
                .disabled(updates.step == .checking || updates.step == .downloading)
        }
    }

    private func run(_ moment: UpdateController.Moment) {
        Task { await updates.install(moment) }
    }
}
