import AgentCore
import AppKit
import UniformTypeIdentifiers

/// Opens a clicked file in an editor, or shows it in Finder when opening could run something.
@MainActor
enum FileOpener {
    private struct Editor {
        let bundleID: String
        let scheme: String
    }

    private static let editors = [
        Editor(bundleID: "com.todesktop.230313mzl4w4u92", scheme: "cursor"),
        Editor(bundleID: "com.microsoft.VSCode", scheme: "vscode"),
    ]

    static func open(_ file: ClickedFile) {
        let url = URL(fileURLWithPath: file.path)
        guard file.mayOpen else {
            reveal(url)
            return
        }
        if let editor = installedEditor(), let link = file.editorURL(scheme: editor.scheme) {
            open(link, with: editor.app, orReveal: url)
        } else if let app = NSWorkspace.shared.urlForApplication(toOpen: UTType.plainText) {
            // Not the file's own default app: that is a browser for .html, and for .py it can be one that runs it.
            open(url, with: app, orReveal: url)
        } else {
            reveal(url)
        }
    }

    /// With both installed, the one that is running.
    private static func installedEditor() -> (app: URL, scheme: String)? {
        let isRunning = { (editor: Editor) in
            !NSRunningApplication.runningApplications(withBundleIdentifier: editor.bundleID).isEmpty
        }
        let found = (editors.filter(isRunning) + editors).lazy.compactMap { editor in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: editor.bundleID).map { (app: $0, scheme: editor.scheme) }
        }
        return found.first
    }

    private static func open(_ url: URL, with app: URL, orReveal file: URL) {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
            guard let error = error as NSError? else { return }
            Log.terminal.error("open file failed error=\(error.domain, privacy: .public) \(error.code, privacy: .public)")
            Task { @MainActor in reveal(file) }
        }
    }

    private static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
