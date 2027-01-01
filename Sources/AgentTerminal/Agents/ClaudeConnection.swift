import AgentCore
import AppKit
import SwiftUI

/// Connects Claude accounts to the app, after the user saw the change and clicked.
@MainActor
final class ClaudeConnection: NSObject {
    private let accounts: ClaudeAccounts
    private var window: NSWindow?
    private var model: ConnectModel?
    /// After Connect, and at the start when Claude was connected before.
    var onConnected: (() -> Void)?

    init(accounts: ClaudeAccounts) {
        self.accounts = accounts
    }

    /// Only reads. The files are never written without a click.
    func checkAtStart() {
        Task {
            await accounts.refresh()
            if accounts.all.contains(where: accounts.isConnected) { onConnected?() }
        }
    }

    func presentConnect() {
        present(connecting: true)
    }

    func presentDisconnect() {
        present(connecting: false)
    }

    private func present(connecting: Bool) {
        if let window, model?.connecting == connecting { return window.makeKeyAndOrderFront(nil) }
        window?.close()
        let model = ConnectModel(connecting: connecting)
        let view = ConnectView(
            model: model, onConfirm: { [weak self] in self?.apply(model) }, onCancel: { [weak self] in self?.window?.close() }
        )
        let panel = NSPanel(contentViewController: NSHostingController(rootView: view))
        panel.styleMask = [.titled, .closable]
        panel.title = connecting ? "Connect Claude Code" : "Disconnect Claude Code"
        panel.isReleasedWhenClosed = false
        ThemedWindows.add(panel)
        panel.delegate = self
        panel.center()
        self.model = model
        window = panel
        Task {
            // The accounts that are known already, and then again with the new ones.
            await fill(model)
            panel.makeKeyAndOrderFront(nil)
            await accounts.refresh()
            await fill(model)
            model.isLooking = false
        }
    }

    private func fill(_ model: ConnectModel) async {
        let all = accounts.all, connecting = model.connecting
        model.items = await Task.detached { all.map { Self.item(for: $0, connecting: connecting) } }.value
    }

    private nonisolated static func item(for account: ClaudeAccount, connecting: Bool) -> ConnectItem {
        let file = ClaudeSettingsFile(fileURL: account.settingsURL, now: Date())
        do {
            return ConnectItem(account: account, file: file, result: .success(try file.prepare(connecting: connecting)))
        } catch {
            return ConnectItem(account: account, file: file, result: .failure(error as? ClaudeSettingsError ?? .unreadable))
        }
    }

    private func apply(_ model: ConnectModel) {
        let chosen = model.chosen, connecting = model.connecting
        window?.close()
        Task {
            let problems = await Task.detached { chosen.map(Self.write) }.value
            await accounts.readStates()
            let changed = zip(chosen, problems).filter { $0.1 == nil }.map(\.0.account)
            showResult(changed: changed, problems: zip(chosen, problems).compactMap { item, problem in
                problem.map { "\(item.account.name): \($0.reason)" }
            }, connecting: connecting)
            if connecting, !changed.isEmpty { onConnected?() }
        }
    }

    /// Nil when it worked.
    private nonisolated static func write(_ item: ConnectItem) -> ClaudeSettingsError? {
        do {
            try item.file.apply(item.result.get())
            return nil
        } catch {
            Log.settings.error("settings not changed")
            return error as? ClaudeSettingsError ?? .writeFailed
        }
    }

    private func showResult(changed: [ClaudeAccount], problems: [String], connecting: Bool) {
        Log.settings.info("\(connecting ? "connected" : "disconnected", privacy: .public) count=\(changed.count, privacy: .public)")
        let alert = NSAlert()
        alert.alertStyle = problems.isEmpty ? .informational : .warning
        let done = connecting ? "Connected" : "Disconnected"
        alert.messageText = changed.isEmpty
            ? "Could not change settings" : "\(done) \(changed.map(\.name).formatted(.list(type: .and)))"
        let advice = connecting
            ? "Restart Claude sessions that were already open.\nIn a new folder, accept Claude's trust question first; hooks wait for it."
            : "Restart Claude sessions that were already open."
        alert.informativeText = (problems + (changed.isEmpty ? [] : [advice])).joined(separator: "\n\n")
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

extension ClaudeConnection: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        window = nil
        model = nil
    }
}
