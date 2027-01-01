import AgentCore
import Foundation

/// The one place that reads and saves settings.
@MainActor
final class SettingsStore: ObservableObject {
    private static let saveDelay: TimeInterval = 0.5

    @Published private(set) var settings: AppSettings
    /// Why changes are not saved. Nil when all is well.
    @Published private(set) var problem: String?
    private let file: SettingsFile?
    private var observers: [(AppSettings, AppSettings) -> Void] = []
    private var saveTimer: Timer?

    /// Without a file, as in tests, nothing is read or written.
    init(file: SettingsFile? = nil) {
        self.file = file
        do {
            settings = try file?.load() ?? AppSettings()
        } catch {
            settings = AppSettings()
            problem = error as? SettingsFile.Problem == .newerVersion
                ? "settings.json is from a newer version. Changes are not saved."
                : "settings.json is not valid, so it was left alone. Changes are not saved."
            Log.settings.error("settings not loaded error=\(String(describing: error), privacy: .public)")
        }
    }

    var shortcuts: ShortcutRules { ShortcutRules(changed: settings.shortcuts) }

    /// Called with the old and the new settings, after each change.
    func observe(_ observer: @escaping (AppSettings, AppSettings) -> Void) {
        observers.append(observer)
    }

    func update(_ change: (inout AppSettings) -> Void) {
        let old = settings
        var new = old
        change(&new)
        new = new.limited()
        guard new != old else { return }
        settings = new
        observers.forEach { $0(old, new) }
        saveSoon()
    }

    /// Also called when the app quits.
    func saveNow() {
        guard saveTimer != nil else { return }
        saveTimer?.invalidate()
        saveTimer = nil
        do {
            try file?.save(settings)
        } catch {
            problem = "The settings could not be saved."
            Log.settings.error("settings not saved error=\(String(describing: error), privacy: .public)")
        }
    }

    private func saveSoon() {
        guard file != nil, problem == nil else { return }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: Self.saveDelay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.saveNow() }
        }
    }
}
