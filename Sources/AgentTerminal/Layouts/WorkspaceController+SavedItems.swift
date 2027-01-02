import AgentCore
import AppKit

/// What saved layouts and saved prompts have in common. `noun` is "layout" or "prompt".
extension WorkspaceController {
    func deleteSaved<Item>(_ name: String, from library: SavedItemLibrary<Item>?, noun: String, detail: String?) {
        Task {
            let title = "Delete the \(noun) \"\(name)\"?"
            guard await askGit(title, detail: detail, button: "Delete", destroys: true) else { return }
            changeSaved(library, noun: noun) { await $0.delete(name) }
        }
    }

    func changeSaved<Item>(
        _ library: SavedItemLibrary<Item>?, noun: String, _ change: @escaping (SavedItemLibrary<Item>) async -> Bool
    ) {
        guard let library else { return }
        Task {
            guard await !change(library) else { return }
            _ = await askGit(
                "The \(noun)s could not be changed.",
                detail: "This file could not be read or written, so it was left as it is:\n\n\(library.path)", button: nil
            )
        }
    }
}
