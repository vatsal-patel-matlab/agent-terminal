import AgentCore
import AppKit

/// Files and pictures dropped on the terminal. Claude attaches a picture when its path is pasted.
extension AgentTerminalView {
    func acceptDrops() {
        let promised = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
        registerForDraggedTypes([.fileURL, .png, .tiff] + promised)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        if let files, !files.isEmpty {
            pasteDropped(files)
            return true
        }
        if let picture = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            Task { [weak self] in
                do {
                    let file = try await DroppedPicture.save(picture)
                    self?.pasteDropped([file])
                } catch {
                    self?.dropFailed(error)
                }
            }
            return true
        }
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver]
        guard let promises, !promises.isEmpty else { return false }
        return receive(promises)
    }

    /// Photos and some browsers write the file only after the drop.
    private func receive(_ promises: [NSFilePromiseReceiver]) -> Bool {
        do {
            let folder = try DroppedPicture.makeFolder()
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, operationQueue: DroppedPicture.queue) { file, error in
                    Task { @MainActor [weak self] in
                        if let error {
                            self?.dropFailed(error)
                        } else {
                            self?.pasteDropped([file])
                        }
                    }
                }
            }
            return true
        } catch {
            dropFailed(error)
            return false
        }
    }

    private func pasteDropped(_ files: [URL]) {
        guard let text = DroppedPaths.text(for: files.map(\.path)) else {
            Log.terminal.error("drop refused reason=unsafe file name")
            NSSound.beep()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        onMouseDown?()
        onPaste?()
        PromptSender.paste(text, to: self)
    }

    private func dropFailed(_ error: any Error) {
        let error = error as NSError
        Log.terminal.error("drop failed error=\(error.domain, privacy: .public) \(error.code, privacy: .public)")
        NSSound.beep()
    }
}

/// Keeps a dropped picture that has no file yet. macOS empties this folder by itself.
enum DroppedPicture {
    static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    static func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentTerminalDrops")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        return folder
    }

    /// Not on the main actor, because a big picture takes a while to convert.
    static func save(_ data: Data) async throws -> URL {
        guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let file = try makeFolder().appendingPathComponent("image.png")
        try png.write(to: file)
        return file
    }
}
