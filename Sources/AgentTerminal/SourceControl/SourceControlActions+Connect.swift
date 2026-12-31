import AgentCore
import AppKit

/// The two things a row does outside its own list. The page that owns the diff fills them in.
@MainActor
final class ActionRelay {
    var select: (ReviewScope) -> Void = { _ in }
    var focusDiff: () -> Void = {}
    var leave: () -> Void = {}
}

@MainActor
extension SourceControlActions {
    mutating func connect(to source: SourceControlController, relay: ActionRelay) {
        func start(_ work: @escaping (SourceControlController) async -> Void) {
            Task { [weak source] in if let source { await work(source) } }
        }
        select = { relay.select($0) }
        focusDiff = { relay.focusDiff() }
        leave = { relay.leave() }
        toggleStage = { items in start { await $0.toggleStage(items) } }
        discard = { items in start { await $0.discard(items) } }
        commit = { start { await $0.commit() } }
        undo = { commit in start { await $0.undo(commit) } }
        sync = { start { await $0.sync() } }
        fetch = { start { await $0.fetch() } }
        switchBranch = { branch in start { await $0.switchTo(branch) } }
        newBranch = { start { await $0.newBranch() } }
        next = { [weak source] action in
            if let source, let folder = source.folder { source.perform(action, folder) }
        }
        func url(_ file: ChangedFile) -> URL? {
            source.folder.map { URL(fileURLWithPath: $0).appendingPathComponent(file.path) }
        }
        open = { file in if let url = url(file) { NSWorkspace.shared.open(url) } }
        reveal = { file in if let url = url(file) { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
        copyPath = { file in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(file.path, forType: .string)
        }
    }
}
