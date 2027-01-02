import AgentCore
import SwiftUI

/// What Connect or Disconnect would do to the settings file of one account.
struct ConnectItem: Identifiable {
    let account: ClaudeAccount
    let file: ClaudeSettingsFile
    let result: Result<ClaudeSettingsPreparation, ClaudeSettingsError>

    var id: String { account.id }

    var canChange: Bool { (try? result.get().writes) == true }

    func note(connecting: Bool) -> String {
        switch result {
        case .failure(let problem): return problem.reason
        case .success(let prepared) where !prepared.writes: return connecting ? "Already connected" : "Not connected"
        case .success(let prepared):
            let backup = prepared.backupFileName.map { "Backup: \($0)" } ?? "No backup, because the file is new."
            let old = connecting && prepared.state == .outdated ? "Our old entries will be replaced." : nil
            return [prepared.statusLine.note(connecting: connecting), old, backup].compactMap { $0 }.joined(separator: "\n")
        }
    }
}

@MainActor
final class ConnectModel: ObservableObject {
    let connecting: Bool
    @Published var items: [ConnectItem] = []
    @Published var skipped: Set<String> = []
    @Published var isLooking = true

    init(connecting: Bool) {
        self.connecting = connecting
    }

    var chosen: [ConnectItem] { items.filter { $0.canChange && !skipped.contains($0.id) } }
}

/// Shows every account and the exact change, and waits for a click.
struct ConnectView: View {
    @ObservedObject var model: ConnectModel
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SheetTitle(
                symbol: model.connecting ? "link" : "minus.circle",
                title: model.connecting ? "Connect Claude Code" : "Disconnect Claude Code"
            )
            ForEach(model.items) { item in
                Toggle(isOn: isChosen(item)) { label(of: item) }
                    .toggleStyle(.checkbox)
                    .disabled(!item.canChange)
            }
            if model.isLooking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for more accounts in your shell…").foregroundStyle(Color(Theme.mutedText))
                }
            }
            Text(ClaudeHooks.changeText(connecting: model.connecting)).fontWeight(.medium)
            ScrollView {
                Text(ClaudeHooks.entryText(connecting: model.connecting))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(Theme.window), in: RoundedRectangle(cornerRadius: Theme.controlRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Color(Theme.hairline)))
            HStack {
                Button("Cancel", action: onCancel)
                    .buttonStyle(DashboardButtonStyle(kind: .quiet))
                    .keyboardShortcut(.cancelAction)
                Spacer()
                BlockedReason(text: blocked)
                Button(action: onConfirm) {
                    ButtonFace(title: model.connecting ? "Connect" : "Disconnect", shortcut: "↩")
                }
                    .buttonStyle(DashboardButtonStyle(kind: .accent))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.chosen.isEmpty)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(Theme.text))
        .padding(22)
        .frame(width: 640, height: 560)
        .background(Color(Theme.raised))
    }

    private var blocked: String? {
        guard model.chosen.isEmpty else { return nil }
        if model.items.contains(where: \.canChange) { return "Tick at least one account." }
        // While it looks, the spinner above already says so.
        return model.isLooking ? nil : "There is nothing to change."
    }

    private func label(of item: ConnectItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.account.name).fontWeight(.medium)
            Group {
                Text(path(of: item)).textSelection(.enabled)
                Text(item.note(connecting: model.connecting))
            }
            .font(.system(size: 11))
            .foregroundStyle(Color(Theme.mutedText))
        }
        .padding(.leading, 4)
    }

    /// A linked file stays a link, so the file that really changes is named too.
    private func path(of item: ConnectItem) -> String {
        let shown = item.account.settingsURL.path
        guard let real = try? item.result.get().resolvedURL.path, real != shown else { return shown }
        return "\(shown)\nReal file: \(real)"
    }

    private func isChosen(_ item: ConnectItem) -> Binding<Bool> {
        Binding(get: { item.canChange && !model.skipped.contains(item.id) }, set: { on in
            if on { model.skipped.remove(item.id) } else { model.skipped.insert(item.id) }
        })
    }
}

extension ClaudeHooks {
    static func changeText(connecting: Bool) -> String {
        connecting
            ? "These entries and the status line will be set in each ticked file. Nothing else in it changes."
            : "These entries, whose command contains \(AgentTerminalHook.marker), will be removed from each ticked file."
    }

    static func entryText(connecting: Bool) -> String {
        let hooks = entries.map { entry in
            let event = entry.matcher.map { "\(entry.event) (matcher \($0))" } ?? entry.event
            return connecting ? "\(event)\n\(entry.command)\n" : event
        }
        return (hooks + (connecting ? ClaudeStatusLine.entryTexts : ["statusLine (only our part)"])).joined(separator: "\n")
    }
}

extension ClaudeStatusLine {
    static var entryTexts: [String] {
        [
            "statusLine, when you have your own\n\(command(running: "YOUR COMMAND"))\n",
            "statusLine, when you have none\n\(command(running: ""))\n",
        ]
    }
}

extension ClaudeStatusLine.Kind {
    /// What happens to the status line of this account.
    func note(connecting: Bool) -> String? {
        switch (self, connecting) {
        case (.none, true): return "Status line: you have none, so ours is added. It shows how full the context is, only in this app."
        case (.own, true), (.wrapped, true):
            return "Status line: yours goes on as before. Our command runs around it and gives the app a copy of its input, for usage."
        case (.added, true): return "Status line: ours shows how full the context is."
        case (.unknown, true): return "Status line: it has an unknown form, so it stays as it is and usage is not shown."
        case (.wrapped, false): return "Status line: your own command is put back exactly."
        case (.added, false): return "Status line: ours is removed."
        case (.unknown, false): return "Status line: it was changed by somebody else, so it stays as it is."
        case (.none, false), (.own, false): return nil
        }
    }
}

extension ClaudeSettingsError {
    var reason: String {
        switch self {
        case .claudeNotFound: return "The folder is not there yet. Start this Claude once first."
        case .notJSON, .notAnObject, .hooksWrongShape: return "The settings file is not valid JSON, so it cannot be changed."
        case .fileChanged: return "The file changed meanwhile, so nothing was written. Try again."
        case .backupExists: return "A backup with that name already exists, so nothing was changed."
        case .backupFailed: return "The backup could not be saved, so nothing was changed."
        case .otherKeysChanged, .writeFailed: return "The settings could not be saved safely. Nothing was changed."
        case .unreadable: return "The settings file cannot be read."
        }
    }
}
