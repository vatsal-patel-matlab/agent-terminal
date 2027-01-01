import AgentCore
import AppKit
import SwiftUI

struct PhoneAccessView: View {
    @ObservedObject var access: PhoneAccess
    let sessions: PhoneSessions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                power
                if let problem = access.problem { PhoneProblemText(text: problem) }
                Hairline()
                address
                Hairline()
                PhonePairingView(access: access)
                Hairline()
                PhoneProjectsView(sessions: sessions)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(Theme.text))
        .background(Color(Theme.raised))
    }

    private var power: some View {
        HStack(spacing: 12) {
            Image(systemName: access.isOn ? "iphone.radiowaves.left.and.right" : "iphone.slash")
                .font(.system(size: 20))
                .foregroundStyle(Color(access.isOn ? Theme.statusDone : Theme.mutedText))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(access.isOn ? "Phone access is on" : "Phone access is off").font(.system(size: 15, weight: .medium))
                PhoneNote(text: powerNote)
            }
            Spacer(minLength: 12)
            if access.isOn {
                Button("Turn Off") { access.turnOff() }
                    .buttonStyle(DashboardButtonStyle(kind: .filled))
            } else {
                Button("Turn On") { access.turnOn() }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
            }
        }
    }

    private var powerNote: String {
        guard let end = access.endsAt else { return "No phone can reach this Mac through Agent Terminal." }
        let time = end.formatted(date: .abbreviated, time: .shortened)
        return "Turns off by itself: \(time). Until then, the Mac does not sleep by itself."
    }

    private var address: some View {
        PhoneSection(title: "Tailscale") {
            TextField("my-mac.tail1234.ts.net", text: $access.host)
                .textFieldStyle(.roundedBorder)
                .disabled(access.isOn)
                .accessibilityLabel("This Mac's Tailscale address")
            PhoneNote(text: access.isOn
                ? "Turn phone access off to change the address."
                : "This Mac's address in your Tailscale network. HTTPS must be on in Tailscale.")
            Text("Run this once in a terminal:")
            HStack(spacing: 8) {
                Text(PhoneAccess.serveCommand)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(Theme.codeText))
                    .textSelection(.enabled)
                Spacer(minLength: 8)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(PhoneAccess.serveCommand, forType: .string)
                }
                .buttonStyle(DashboardButtonStyle(kind: .filled, isSmall: true))
                .accessibilityLabel("Copy the Tailscale command")
            }
            .padding(10)
            .background(Color(Theme.field))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius))
            PhoneNote(text: "Use Serve, which only your own Tailscale network can reach. Never use Funnel: it is public. Agent Terminal does not run this command for you.")
        }
    }
}

struct PhoneSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct PhoneNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Color(Theme.mutedText))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct PhoneProblemText: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color(Theme.statusPermission))
            .fixedSize(horizontal: false, vertical: true)
    }
}
