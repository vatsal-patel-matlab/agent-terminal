import AgentCore
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Pairs a phone and lists the paired ones.
struct PhonePairingView: View {
    @ObservedObject var access: PhoneAccess

    var body: some View {
        PhoneSection(title: "Phones") {
            ForEach(access.phones) { phone in row(phone) }
            if access.phones.isEmpty { PhoneNote(text: "No phone is paired.") }
            step
        }
    }

    private func row(_ phone: PairedPhone) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(phone.name)
                PhoneNote(text: "\(phone.login), last used \(phone.lastUsedAt.formatted(date: .abbreviated, time: .omitted))")
            }
            Spacer(minLength: 12)
            Button("Remove") { access.remove(phone.id) }
                .buttonStyle(DashboardButtonStyle(kind: .filled, isSmall: true))
                .help("This phone loses access at once")
                .accessibilityLabel("Remove \(phone.name)")
        }
    }

    @ViewBuilder private var step: some View {
        switch access.pairingStep {
        case .none:
            Button("Pair a Phone") { access.startPairing() }
                .buttonStyle(DashboardButtonStyle(kind: .filled))
                .disabled(!access.isOn)
            if !access.isOn { PhoneNote(text: "Turn phone access on to pair a phone.") }
        case .code(let address, let endsAt):
            code(address, endsAt: endsAt)
        case .confirm(let waiting, _):
            confirm(waiting)
        case .finishing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Waiting for the phone to finish…")
                Spacer(minLength: 12)
                cancelButton
            }
        }
    }

    private func code(_ address: String, endsAt: Date) -> some View {
        HStack(alignment: .top, spacing: 16) {
            QRCodeImage(text: address)
                .frame(width: 200, height: 200)
                .accessibilityLabel("QR code to pair a phone")
            VStack(alignment: .leading, spacing: 10) {
                Text("Scan this with your phone's camera. Tailscale must be on there.")
                    .fixedSize(horizontal: false, vertical: true)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(endsAt.timeIntervalSince(context.date).rounded(.up)))
                    PhoneNote(text: "Works once, for \(left) more seconds.")
                }
                cancelButton
            }
        }
    }

    /// No default key: Return must never pair a phone.
    private func confirm(_ waiting: PhonePairing.Waiting) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Does your phone show this number?")
            Text(waiting.number)
                .font(.system(size: 34, weight: .semibold, design: .monospaced))
                .accessibilityLabel(waiting.number.map(String.init).joined(separator: " "))
            Text("Tailscale login: \(VisibleText.show(waiting.login))").textSelection(.enabled)
            Text("Phone: \(waiting.name)")
            PhoneNote(text: "Pair only if the number is the same and this is your own login. This phone can then start Claude and allow its commands.")
            HStack(spacing: 8) {
                Button("Pair") { access.confirmPairing() }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                cancelButton
            }
        }
    }

    private var cancelButton: some View {
        Button("Cancel") { access.cancelPairing() }
            .buttonStyle(DashboardButtonStyle(kind: .quiet))
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Cancel pairing")
    }
}

/// Drawn here, so the code never leaves the app.
private struct QRCodeImage: View {
    let text: String

    var body: some View {
        if let image {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                // A camera needs the white edge.
                .padding(12)
                .background(Color.white)
        } else {
            PhoneProblemText(text: "The code could not be drawn. Try again.")
        }
    }

    private var image: NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let drawn = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return NSImage(cgImage: drawn, size: output.extent.size)
    }
}
