import AgentCore
import AppKit
import Foundation

@MainActor
final class ClaudeConnection: NSObject {
    private static let settingsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude")
        .appendingPathComponent("settings.json")

    private let queue = DispatchQueue(label: "dev.agentterminal.settings")
    private var isBusy = false
    private var applyInFlight = false
    private var window: NSWindow?
    /// After Connect, and at the start when Claude was connected before.
    var onConnected: (() -> Void)?

    /// True when the entries come from an older version of the app, so they cannot carry answers.
    private(set) var needsUpdate = false
    /// True when our hooks are in the settings file. New Task needs this.
    private(set) var isConnected = false

    /// Only reads. The file is never written without a click.
    func checkAtStart() {
        let url = Self.settingsURL
        queue.async { [weak self] in
            let state = try? ClaudeSettingsFile(fileURL: url, now: Date()).prepare(connecting: true).state
            DispatchQueue.main.async {
                self?.needsUpdate = state == .outdated
                self?.isConnected = state == .connected || state == .outdated
                if state == .connected || state == .outdated {
                    self?.onConnected?()
                }
            }
        }
    }

    func presentConnect() {
        present(connecting: true)
    }

    func presentDisconnect() {
        present(connecting: false)
    }

    private func present(connecting: Bool) {
        guard !isBusy else { return }
        isBusy = true
        let url = Self.settingsURL
        queue.async { [weak self] in
            let file = ClaudeSettingsFile(fileURL: url, now: Date())
            do {
                let prepared = try file.prepare(connecting: connecting)
                DispatchQueue.main.async {
                    self?.showPreview(prepared, connecting: connecting, file: file)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.showFailure(error, url: url)
                    self?.isBusy = false
                }
            }
        }
    }

    private func showPreview(_ prepared: ClaudeSettingsPreparation, connecting: Bool, file: ClaudeSettingsFile) {
        if connecting, prepared.state == .connected, !prepared.writes {
            showNotice(
                title: "Already connected",
                text: "Claude Code is already connected. Nothing was changed.\n\n\(Self.settingsURL.path)"
            )
            isBusy = false
            return
        }
        if !connecting, prepared.state == .notConnected, !prepared.writes {
            showNotice(
                title: "Not connected",
                text: "There is nothing of ours to remove. Nothing was changed.\n\n\(Self.settingsURL.path)"
            )
            isBusy = false
            return
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = connecting ? "Connect Claude Code" : "Disconnect Claude Code"
        panel.isReleasedWhenClosed = false
        panel.center()

        let root = NSView(frame: panel.contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]
        panel.contentView = root

        let summary = NSTextField(wrappingLabelWithString: summaryText(prepared, connecting: connecting))
        summary.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(summary)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.string = previewText(connecting: connecting)
        scroll.documentView = textView
        root.addSubview(scroll)

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelPreview))
        cancel.keyEquivalent = "\u{1b}"
        cancel.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(cancel)

        let confirmTitle = connecting ? "Connect" : "Disconnect"
        let confirm = NSButton(title: confirmTitle, target: nil, action: nil)
        confirm.translatesAutoresizingMaskIntoConstraints = false
        confirm.keyEquivalent = "\r"
        confirm.target = self
        confirm.action = connecting ? #selector(confirmConnect) : #selector(confirmDisconnect)
        root.addSubview(confirm)

        NSLayoutConstraint.activate([
            summary.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            summary.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            summary.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            scroll.leadingAnchor.constraint(equalTo: summary.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: summary.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: cancel.topAnchor, constant: -16),
            cancel.trailingAnchor.constraint(equalTo: confirm.leadingAnchor, constant: -12),
            cancel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            confirm.trailingAnchor.constraint(equalTo: summary.trailingAnchor),
            confirm.bottomAnchor.constraint(equalTo: cancel.bottomAnchor),
        ])

        pending = PendingApply(prepared: prepared, file: file, connecting: connecting)
        window = panel
        panel.delegate = self
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            textView.frame.size = NSSize(width: scroll.contentSize.width, height: max(scroll.contentSize.height, textView.fittingSize.height))
        }
    }

    private struct PendingApply {
        let prepared: ClaudeSettingsPreparation
        let file: ClaudeSettingsFile
        let connecting: Bool
    }

    private var pending: PendingApply?

    private func summaryText(_ prepared: ClaudeSettingsPreparation, connecting: Bool) -> String {
        var lines = ["File: \(Self.settingsURL.path)"]
        let real = prepared.resolvedURL.path
        if real != Self.settingsURL.path {
            lines.append("Real file: \(real)")
        }
        if connecting, prepared.state == .outdated {
            lines.append("Our old entries will be replaced.")
        }
        if let backup = prepared.backupFileName {
            lines.append("Backup: \(backup)")
        } else {
            lines.append("No backup (the file is new or already in this state).")
        }
        return lines.joined(separator: "\n")
    }

    /// Only our own entries. The rest of the file is private and does not change.
    private func previewText(connecting: Bool) -> String {
        let entries = ClaudeHooks.entries.map { entry in
            let event = entry.matcher.map { "\(entry.event) (matcher \($0))" } ?? entry.event
            return connecting ? "\(event)\n\(entry.command)\n" : event
        }
        let title = connecting
            ? "These entries will be added. Nothing else in the file changes."
            : "These entries, whose command contains \(AgentTerminalHook.marker), will be removed."
        return title + "\n\n" + entries.joined(separator: "\n")
    }

    @objc private func cancelPreview() {
        window?.close()
        finishPreview()
    }

    @objc private func confirmConnect() {
        applyPending()
    }

    @objc private func confirmDisconnect() {
        applyPending()
    }

    private func applyPending() {
        guard let pending else {
            finishPreview()
            return
        }
        applyInFlight = true
        window?.close()
        let url = Self.settingsURL
        queue.async { [weak self] in
            do {
                try pending.file.apply(pending.prepared)
                DispatchQueue.main.async {
                    self?.needsUpdate = false
                    self?.isConnected = pending.connecting
                    if pending.connecting {
                        Log.settings.info("connected")
                    } else {
                        Log.settings.info("disconnected")
                    }
                    self?.showNotice(
                        title: pending.connecting ? "Connected" : "Disconnected",
                        text: """
                        Restart Claude sessions that were already open.
                        In a new folder, accept Claude's trust question first; hooks wait for it.

                        \(url.path)
                        """
                    )
                    self?.finishPreview()
                    if pending.connecting {
                        self?.onConnected?()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.showFailure(error, url: url)
                    self?.finishPreview()
                }
            }
        }
    }

    private func finishPreview() {
        window = nil
        pending = nil
        applyInFlight = false
        isBusy = false
    }

    private func showNotice(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showFailure(_ error: Error, url: URL) {
        let message: String
        if let settingsError = error as? ClaudeSettingsError {
            message = Self.message(for: settingsError, url: url)
        } else {
            message = "Could not update the Claude Code settings. Nothing was changed.\n\n\(url.path)"
        }
        Log.settings.error("settings failed")
        let alert = NSAlert()
        alert.messageText = "Could not change settings"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private static func message(for error: ClaudeSettingsError, url: URL) -> String {
        let path = url.path
        switch error {
        case .claudeNotFound:
            return "Claude Code was not found. Nothing was changed.\n\n\(path)"
        case .notJSON, .notAnObject, .hooksWrongShape:
            return "The settings file is not valid JSON, so nothing was changed.\n\n\(path)"
        case .fileChanged:
            return "The file changed, so nothing was written. Try again.\n\n\(path)"
        case .backupExists:
            return "A backup with that name already exists, so nothing was changed.\n\n\(path)"
        case .backupFailed:
            return "The backup could not be saved, so nothing was changed.\n\n\(path)"
        case .otherKeysChanged, .writeFailed:
            return "The settings could not be saved safely. Nothing was changed.\n\n\(path)"
        }
    }
}

extension ClaudeConnection: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        window = nil
        if !applyInFlight {
            pending = nil
            isBusy = false
        }
    }
}
