import AgentCore
import Foundation

/// Remembers the tabs for the next start. A shell does not say that it changed its folder, so this looks by itself.
@MainActor
final class TabMemory {
    /// A crash loses at most the changes of this time.
    private static let gap: TimeInterval = 5

    private let file: PrivateFile
    private let settings: TabSettings
    private let writer = DispatchQueue(label: "dev.agentterminal.tabs", qos: .utility)
    private var timer: Timer?
    private var saved: SavedWorkspace?
    /// Nil before the tabs are open and after the last save, so an emptied window is never saved.
    private var read: (() -> SavedWorkspace?)?

    init(url: URL, settings: TabSettings) {
        file = PrivateFile(url: url)
        self.settings = settings
    }

    var resumesClaude: Bool { settings.reopens && settings.resumesClaude }

    /// The tabs of the last time. Nil when there are none, or when the user does not want them.
    func lastTabs() -> SavedWorkspace? {
        guard settings.reopens else { return nil }
        do {
            return try file.load(SavedWorkspace.self)
        } catch {
            Log.layouts.error("saved tabs cannot be read, starting with one tab")
            return nil
        }
    }

    func start(reading read: @escaping () -> SavedWorkspace?) {
        self.read = read
        timer = Timer.scheduledTimer(withTimeInterval: Self.gap, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.saveIfChanged() }
        }
    }

    /// The last save, while all tabs are still open. Waits until it is on the disk.
    func finish() {
        saveIfChanged()
        timer?.invalidate()
        read = nil
        writer.sync {}
    }

    private func saveIfChanged() {
        guard settings.reopens, let now = read?(), now != saved else { return }
        saved = now
        writer.async { [file] in
            do {
                try file.save(now)
            } catch {
                Log.layouts.error("tabs could not be saved")
            }
        }
    }
}
