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
            return connecting && prepared.state == .outdated ? "Our old entries will be replaced. \(backup)" : backup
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
            ForEach(model.items) { item in
                Toggle(isOn: isChosen(item)) { label(of: item) }
                    .toggleStyle(.checkbox)
                    .disabled(!item.canChange)
            }
            if model.isLooking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for more accounts in your shell…").foregroundStyle(.secondary)
                }
            }
            Text(ClaudeHooks.changeText(connecting: model.connecting)).fontWeight(.medium)
            ScrollView {
                Text(ClaudeHooks.entryText(connecting: model.connecting))
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
            HStack {
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button(model.connecting ? "Connect" : "Disconnect", action: onConfirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
    }

    private func label(of item: ConnectItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.account.name).fontWeight(.medium)
            Group {
                Text(path(of: item)).textSelection(.enabled)
                Text(item.note(connecting: model.connecting))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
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
            ? "These entries will be added to each ticked file. Nothing else in it changes."
            : "These entries, whose command contains \(AgentTerminalHook.marker), will be removed from each ticked file."
    }

    static func entryText(connecting: Bool) -> String {
        entries.map { entry in
            let event = entry.matcher.map { "\(entry.event) (matcher \($0))" } ?? entry.event
            return connecting ? "\(event)\n\(entry.command)\n" : event
        }.joined(separator: "\n")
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
