import AgentCore
import AppKit

/// Waits for the keys of one action. Its monitor sees them before the menu does.
@MainActor
final class ShortcutRecorder: ObservableObject {
    /// Keys that another action has. The user decides.
    struct Clash: Equatable {
        let shortcut: Shortcut
        let action: AppAction
        let owner: AppAction
    }

    private static let escape = Shortcut(key: Shortcut.NamedKey.escape.rawValue, modifiers: [])
    private static let delete = Shortcut(key: Shortcut.NamedKey.delete.rawValue, modifiers: [])

    @Published private(set) var action: AppAction?
    /// Why the last keys were refused. Recording goes on.
    @Published private(set) var refusal: String?
    @Published var clash: Clash?
    private let settings: SettingsStore
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    }

    func start(_ action: AppAction) {
        stop()
        self.action = action
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if !event.isARepeat { record(Shortcut(event: event)) }
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        keyMonitor = nil
        resignObserver = nil
        action = nil
        refusal = nil
    }

    /// Nil is a key that no menu can have.
    func record(_ shortcut: Shortcut?) {
        guard let action else { return }
        if let shortcut, shortcut == Self.escape { return stop() }
        if let shortcut, shortcut == Self.delete {
            give(nil, to: action)
            return stop()
        }
        guard let shortcut else {
            refusal = "This key cannot be used in a shortcut."
            return
        }
        switch settings.shortcuts.problem(with: shortcut, for: action) {
        case .needsCommand:
            refusal = "Hold ⌘ too. Without it, \(shortcut.symbols) belongs to the terminal."
        case .reserved:
            refusal = "\(shortcut.symbols) already has a fixed use on the Mac or in this app."
        case .usedBy, nil:
            stop()
            propose(shortcut, for: action)
        }
    }

    func reset(_ action: AppAction) {
        stop()
        guard let keys = action.defaultShortcut else { return give(nil, to: action) }
        propose(keys, for: action)
    }

    func resetAll() {
        stop()
        settings.update { $0.shortcuts = [:] }
    }

    func settle(_ clash: Clash) {
        give(clash.shortcut, to: clash.action)
    }

    private func propose(_ shortcut: Shortcut, for action: AppAction) {
        if case .usedBy(let owner) = settings.shortcuts.problem(with: shortcut, for: action) {
            clash = Clash(shortcut: shortcut, action: action, owner: owner)
        } else {
            give(shortcut, to: action)
        }
    }

    private func give(_ shortcut: Shortcut?, to action: AppAction) {
        let changed = settings.shortcuts.giving(shortcut, to: action)
        settings.update { $0.shortcuts = changed }
    }
}
